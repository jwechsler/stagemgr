# What the public (non-admin) order controllers accept from a buyer, whoever is
# logged in. The *_common_params lists in the order helpers are the box office
# ones: they also permit status, notes, service fees and the manual card and
# check fields, none of which may come from a public form.
module PublicOrderCheckout
  extend ActiveSupport::Concern

  PAYMENT_NOT_AVAILABLE = 'That payment method is not available online.'.freeze
  ACTION_NOT_AVAILABLE = 'That action is not available online.'.freeze
  INVALID_TICKET_COUNT = 'Ticket quantities must be whole numbers, zero or more.'.freeze
  INVALID_TICKET_PRICE = 'Ticket prices must be greater than zero.'.freeze
  SEAT_NOT_HELD = 'A selected seat is not held for this order. Please select your seats again.'.freeze

  # The labels of OrdersHelper#convert_button_label_to_state a buyer may use.
  # The others (hold, fulfill, print tickets, update note) are staff-only.
  PUBLIC_BUTTON_LABELS = ['checkout', 'review order', 'assign seats', 'place order', 'order tickets',
                          'make a donation', 'order flexpass', 'make a pledge'].freeze

  private

  def public_common_params
    [:special_offer_code, :hold_under, :payment_type_id, :credit_card_type, :additional_donation,
     :additional_donation_for_other, :credit_card_number, :credit_card_expiration_month,
     :credit_card_expiration_year, :credit_card_verification_number, :flex_pass_code, :member_code,
     :add_to_email_list, :marketing_source,
     { address_attributes: %i[full_name email phone line1 line2 city state zipcode] }]
  end

  def public_ticket_order_params
    public_common_params + [:production_code, :performance_code, :special_request, :digital_ticket,
                            { ticket_line_items_attributes: %i[id ticket_class_id ticket_count price_override
                                                               seat_assignment_id _destroy] }]
  end

  def public_donation_order_params
    public_common_params + [:campaign, { donation_line_items_attributes: %i[amount donation_level] }]
  end

  def public_flex_pass_order_params
    public_common_params + [{ flex_pass_line_item_attributes: %i[id ticket_count flex_pass_offer_id] }]
  end

  def public_membership_order_params
    public_common_params + [:membership_offer_id, :special_request, :gift, :recipient_name, :recipient_email,
                            :gift_date, { membership_line_item_attributes: %i[id membership_offer_id] }]
  end

  # Checks the values just assigned from a public form, before the order is
  # saved or processed. False, with the reason in flash[:error], when the order
  # must be refused. A special request or price the form never offers is dropped.
  def public_order_acceptable?(order)
    drop_unoffered_special_request(order)
    error = public_order_error(order)
    flash[:error] = error if error
    error.nil?
  end

  # process_order for the state a public submit button stands for.
  def process_public_order(order, button_label)
    unless PUBLIC_BUTTON_LABELS.include?(button_label.to_s.downcase)
      flash[:error] = ACTION_NOT_AVAILABLE
      return false
    end

    refresh_default_service_fees(order)
    process_order(order, convert_button_label_to_state(button_label))
  end

  def public_order_error(order)
    return PAYMENT_NOT_AVAILABLE unless public_payment_type?(order)

    ticket_line_items_error(order) if order.is_a?(TicketOrder)
  end

  # The types the billing form offers for this order. Compared by id, because
  # PaymentType#== treats every row of a class as equal.
  def public_payment_type?(order)
    payment_types_for(order, true).map(&:id).include?(order.payment_type_id)
  end

  def drop_unoffered_special_request(order)
    offered = case order
              when TicketOrder then TicketOrder::SEATING_REQUESTS
              when MembershipOrder then Membership::SEATING_REQUESTS
              end
    return if offered.nil? || order.special_request.blank? || offered.include?(order.special_request)

    # Puts back what was saved, which may be staff's own wording.
    order.restore_attributes(['special_request'])
  end

  # Only lines this request added or changed are checked.
  def ticket_line_items_error(order)
    lines = order.ticket_line_items.select { |line| line.changed? && !line.marked_for_destruction? }
    # A buyer names a price only for a pay-what-you-can class.
    lines.each { |line| line.price_override = nil unless line.ticket_class&.ticket_type == TicketClass::DONATION }

    return INVALID_TICKET_COUNT unless lines.all? { |line| whole_ticket_count?(line) }
    return INVALID_TICKET_PRICE if lines.any? { |line| line.price_override && !line.price_override.positive? }

    SEAT_NOT_HELD unless seats_held_for?(order, lines)
  end

  # A blank count is left to the model's own validation.
  def whole_ticket_count?(line)
    count = line.ticket_count_before_type_cast.to_s.strip
    count.empty? || count.match?(/\A\d+\z/)
  end

  # Each newly linked seat is held under this order's uuid, and is not already
  # sold (Assigned) to another order.
  def seats_held_for?(order, lines)
    seat_ids = lines.select(&:seat_assignment_id_changed?).filter_map(&:seat_assignment_id).uniq
    return true if seat_ids.empty?

    SeatAssignment.where(id: seat_ids, order_uuid: order.uuid)
                  .where('status <> ? OR order_id = ?', SeatAssignment::ASSIGNED, order.id)
                  .count == seat_ids.size
  end

  # Fees on a public order are exactly the production's defaults; they are
  # rebuilt when the saved ones differ (the performance changed, or a fee is
  # missing). A box office hold keeps the fees staff gave it.
  def refresh_default_service_fees(order)
    return unless order.is_a?(TicketOrder) && order.transitory? && order.performance && order.exchange_source_id.nil?

    expected = order.performance.production.service_item_templates_new
    return if fee_signatures(order.service_line_items) == fee_signatures(expected)

    order.service_line_items.destroy(order.service_line_items.to_a)
    order.create_default_service_fees
  end

  def fee_signatures(fees)
    fees.map do |fee|
      [fee.description, fee.amount.to_d.round(2), fee.facility_fee.to_d.round(2), fee.suppress_for_pass_payments?]
    end.tally
  end
end

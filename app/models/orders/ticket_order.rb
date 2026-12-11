class TicketOrder < Order
  include TktprintPrintable
  # Icons (star, heart, checkmark) requested on the box office receipt.
  include PrintFlags
  include TicketOrderAdmission
  # Hard cap on shared physical equipment (ResourcedTicketClass device pools).
  include ResourcedStockValidatable
  # Exchange-and-refund: returns the price difference to the original payments.
  include ExchangeRefundable
  # Refunding the last order of an exchange chain settles the whole chain.
  include ExchangeChainRefundable
  # resend_confirmation! (admin Resend Confirmation, Add to Order).
  include TicketConfirmationResendable
  # Add to Order: an addition is its own order until it merges into its target.
  include TicketOrderMergeable
  # LEGACY: pre-per-seat aggregated line items (reconcile + split helper).
  include LegacyAggregateLineItems
  # Delivery choice (digital QR or box office pickup), ticket token and the
  # fulfilled-via stamp.
  include DigitalTicketable

  SEATING_REQUESTS = (
    WHEELCHAIR, WHEELCHAIR_TRANSFER, STAIRS =
      'Wheelchair (no transfer)', 'Wheelchair (can transfer)', 'No stairs')

  before_validation :set_tickets_for_pass_redemption
  before_validation :unassign_seats_when_performance_changes, if: :performance_id_changed?
  # Entering a status that gives the seats up frees them (SeatRelease). Not
  # gated on the production having reserved seating: one whose seat map was
  # removed later still has seats held under the order's uuid.
  before_save :unassign_seats, if: -> { status_changed? && SeatRelease.releasing_status?(status) }

  before_save :set_theater
  before_save :remove_empty_ticket_lines

  after_save :finalize_seat_assignments
  after_save :sync_reserved_seat_price_overrides
  after_save :update_attendance_record

  before_destroy :unassign_seats
  before_destroy :reverse_source_exchange_payments, if: :exchanging?

  # Cancelling destroys the order row, so the scheduled CalculateHouseCountsJob
  # sweep (keyed on orders.updated_at) can never see it; refresh directly instead.
  after_commit :queue_house_count_refresh, on: %i[update destroy]

  attr_accessor :selected_production

  has_many :ticket_line_items, :foreign_key => :order_id, inverse_of: :ticket_order
  belongs_to :exchange_source, class_name: "TicketOrder", optional: true
  belongs_to :split_source, class_name: "TicketOrder", optional: true
  delegate :production, to: :performance
  accepts_nested_attributes_for :ticket_line_items, allow_destroy: true

  validates_associated :ticket_line_items
  validates :performance, presence: true
  validate :ticket_allocations_present, :unless => :allow_deletion?
  # Ticket limits and capacity are checked while an order is being placed
  # (NEW/HOLD/PROCESSING/EXCHANGING). Once settled the sale is made: later
  # inventory changes (a lowered ticket limit, reduced capacity) must not stop
  # the order being saved again -- e.g. PrintBatchJob marking it FULFILLED
  # after its tickets have printed. Every path to PROCESSED validates first:
  # transition_processing_to_processed! checks valid? while still PROCESSING,
  # and exchanges save while EXCHANGING in begin_exchange!.
  validate :ticket_stock_available, :unless => -> { allow_deletion? || settled? }
  validate :seat_assignments_complete?, :if => :seating_check_required?
  validates :uuid, presence: true
  # Checked at Review Order (PROCESSING) and again before the pass is redeemed
  # (PROCESSED, ChargeAfterChecks#ready_to_charge?).
  validate :donation_card_present, if: -> { [PROCESSING, PROCESSED].include?(status) }

  validates_each :status do |record, _attr, value|
    unless record.allow_deletion?
      if value == PROCESSED
        unless record.ticket_line_items.empty? || record.number_of_tickets > 0
          record.errors.add(:ticket_line_items, "must contain at least one ticket.")
        end
        if !record.performance.nil? && record.performance.restricted_payment_types.include?(record.payment_type)
          record.errors.add(:payment_type, "is not allowed for this event")
        end
      end
    end
  end

  def ticket_allocations_present
    return if ticket_line_items.empty? || performance.nil?

    allocated_classes = performance.ticket_class_allocations.map(&:ticket_class)
    ticket_line_items.each do |tli|
      next if allocated_classes.include?(tli.ticket_class)

      errors.add(:base,
                 "Missing allocation for #{performance.performance_code} / #{tli.ticket_class.nil? ? 'NIL' : tli.ticket_class.class_code}")
    end
  end

  # A pass pays only for tickets: a donation made with it is charged to a card
  # (Order#build_additional_donation_order), so one must be entered.
  def donation_card_present
    return unless payment_type.is_a?(PassPaymentType) && any_additional_donation_requested?
    return if credit_card_number.present?

    errors.add(:base, 'Please enter a card for your donation.')
  end

  def ticket_stock_available
    return if ticket_line_items.empty?
      ticket_counts_by_class = {}
      ticket_line_items.each do |tli|
        if ticket_counts_by_class.key?(tli.ticket_class_id)
          ticket_counts_by_class[tli.ticket_class_id] += tli.ticket_count
        else
          ticket_counts_by_class[tli.ticket_class_id] = tli.ticket_count
        end
      end
      ticket_counts_by_class.each_key do |key|
        allocation = TicketClassAllocation.find_by_performance_id_and_ticket_class_id(performance_id, key)
        next if allocation.nil?
        number_of_tickets_already_used = TicketLineItem.where(
          'ticket_class_id = ? and performance_id = ? and order_id != ?', key, performance_id, id
        ).joins(:order).sum(:ticket_count)
        next unless !allocation.ticket_limit.nil? && (ticket_counts_by_class[key] + number_of_tickets_already_used > allocation.ticket_limit)
        remainder = allocation.ticket_limit - number_of_tickets_already_used
        if remainder > 0
          errors.add(:base,
                     "There are only #{allocation.ticket_limit - number_of_tickets_already_used} '#{TicketClass.find(key).class_name}' tickets remaining.")
        else
          errors.add(:base, "Sorry, there are no '#{TicketClass.find(key).class_name}' tickets left.")
        end
      end
      seats_left = performance.number_of_seats_left(self)
      if holding_seats? && seats_left < number_of_seats
        errors.add(:base,
                   "There #{seats_left == 1 ? "is" : "are"} only #{seats_left} reservation#{"s" unless seats_left == 1} remaining for the #{performance.performance_date} performance at #{performance.performance_time.to_formatted_s(:standard_time)}.")
      end
    
  end

  # Frees every seat this order holds and every seat link on its line items;
  # see SeatRelease. Callers: the status hook above, before_destroy,
  # convert_to_donation! and release_tickets! (exchange source).
  def unassign_seats
    result = SeatRelease.new(self).apply!
    Rails.logger.info("Released #{result[:seats]} seat(s) and #{result[:links]} seat link(s) for Order #{id} [#{status}]")
  end

  # Frees the seats (and line item seat links) left on the old performance;
  # anything already picked on the new performance stays. See SeatRelease.
  def unassign_seats_when_performance_changes
    SeatRelease.new(self, keep_performance_id: performance_id).apply!
  end

  # def verify_fully_seated
  #   unless seat_assignments_complete?
  #     errors.add :base, "You must select #{self.number_of_seats} #{'seat'.pluralize(self.number_of_seats)} before finalizing this order"
  #   end
  # end

  def seat_assignments_complete?
    unless performance.nil?
      if number_of_tickets > 0 && performance.production.has_reserved_seating? then
        if (seats.reload.size != number_of_seats) then
          errors.add(:seats, " do not match tickets in order (#{number_of_seats} required)")
          return false
        end
        # An order containing only non-seat-holding tickets (number_of_seats
        # == 0) legitimately has no seats — e.g. add-ons or a GA section
        # inside a reserved house.
        if number_of_seats > 0 && seats.size.eql?(0) then
          errors.add(:base, "You must select at least one seat")
          return false
        end
      elsif number_of_tickets.eql?(0) then
        errors.add(:base, "You must purchase at least one ticket")
        return false
      end
    end
    true
  end

  def seatable?
    [Order::NEW, Order::PROCESSED, Order::PROCESSING, Order::EXCHANGING,
     Order::HOLD].include?(status) && performance.production.has_reserved_seating?
  end

  def theater_ids
    [performance.production.theater.id]
  end

  def self.reassign_payments(offer)
    orders = Order.where("id in (select order_id from payments where flex_pass_id in (select id from flex_passes where flex_pass_offer_id = :offer_id))",
                         { :offer_id => offer.id })

    orders.each do |o|
      was = o.to_s
      o.set_ticket_classes_using_offer(offer)
      o.save!
      if was != o.to_s
        puts "Order #{o.id}: #{was} converted to #{o}"
      else
        puts "Order #{o.id}: #{was}"
      end
    end

    nil
  end

  def contains_exchangeable_tickets?
    ticket_line_items.select { |tli| tli.ticket_class.exchangeable? }.count > 0
  end

  # An exchange cannot tell which seats a pass paid for and which another
  # tender did, so an order holding both (e.g. a card-paid seat added to a
  # membership order) is refunded instead (TicketOrderMergeable).
  def exchangeable?
    sold_status? && !paid_with_pass_and_currency?
  end

  # A pass + currency order (e.g. flex pass plus a card-paid Add to Order seat)
  # can't be split: split spreads payments evenly per ticket, losing which
  # seats the pass covered. Same reason exchangeable? refuses it.
  def splittable?
    number_of_tickets > 1 && sold_status? && !paid_with_membership? &&
      !paid_with_pass_and_currency? && !buy_x_get_y_offer?
  end

  def buy_x_get_y_offer?
    special_offer_line_item&.special_offer.is_a?(BuyXGetYSpecialOffer)
  end

  def convertible_to_donation?
    ATTENDING_STATUSES.include?(status) &&
      paid_with_currency? &&
      theater&.accepts_donations?
  end

  def exchanged?
    status == Order::EXCHANGED
  end

  def exchanging?
    status.eql?(Order::EXCHANGING)
  end

  def split?
    status.eql?(Order::SPLIT)
  end

  def in_multi_transactional_state?
    super || [Order::RELEASING, Order::EXCHANGING].include?(status)
  end

  def refundable?
    sold_status?
  end

  def holdable?
    true
  end

  def editable?
    (status == Order::EXCHANGING) || super
  end

  def holding_seats?
    HOLDING_SEAT_STATUSES.include?(status)
  end

  # Preferred name for #holding_seats?. True when this order's status occupies a
  # seat (hold, in-progress checkout, sale, exchange or release) and therefore
  # makes that seat unsellable. "Occupies" avoids confusion with a box-office
  # HOLD, which is only one of these statuses. Exact alias -- same result.
  def occupies_seats?
    holding_seats?
  end

  def sold?
    sold_status?
  end

  def processed_or_fulfilled?
    processed? || fulfilled?
  end

  def seating_check_required?
    # NEW orders can be saved without seats selected yet
    # HOLD, PROCESSING, PROCESSED, and FULFILLED orders must have seats match tickets
    # Terminal statuses (REFUNDED, EXCHANGED, UNCLAIMED, CANCELED, SPLIT) should not validate
    validated_statuses = [Order::HOLD, Order::PROCESSING, Order::PROCESSED, Order::FULFILLED]
    validated_statuses.include?(status)
  end

  def assigned_seats?
    result = false
    ticket_line_items.each { |tli| result ||= tli.ticket_class.assigns_seats? }
    result
  end

  def wheelchair_requested?
    case
    when [WHEELCHAIR, WHEELCHAIR_TRANSFER].include?(special_request) then true
    when performance.production.has_reserved_seating? && seats.any?(&:wheelchair_user?) then true
    else false
    end
  end

  # Per-seat wheelchair choices on a reserved-seating order, worded like the
  # general admission requests (WHEELCHAIR / WHEELCHAIR_TRANSFER), one string per
  # kind with its seat locations sorted, e.g. ["Wheelchair (can transfer): A-07, A-08"].
  # Empty when no seat carries a choice or the production has no reserved seating.
  def seat_wheelchair_requests
    return [] unless performance&.production&.has_reserved_seating?

    [[WHEELCHAIR, :wheelchair?], [WHEELCHAIR_TRANSFER, :transfer?]].filter_map do |wording, kind|
      locations = seats.select(&kind).map { |sa| sa.seat.location }.sort
      "#{wording}: #{locations.join(', ')}" if locations.any?
    end
  end

  def seat_assignments(assignment_types = [])
    if performance.nil?
      r = ""
    elsif performance.production.has_reserved_seating?
      show_seats = if assignment_types.size.eql?(0)
  seats
else
  seats.select do |s|
          assignment_types.include?(s.status)
        end
end
        r = show_seats.map { |s| s.seat.location }.sort.join(', ')
      elsif assigned_seats?
        r = ticket_detail_description.to_s
      else
        r = ""
    end
    r
  end

  # when an order is saved to any status besides "EXCHANGING", any temporary seat assignments
  # are also associated with the newly generated order_id
  def finalize_seat_assignments
    return unless (processed? or held?) and performance.production.has_reserved_seating? and !uuid.nil?
      SeatAssignment.assign_seats_to_saved_order(uuid) unless exchanging?
    
  end

  # For reserved-seating orders, ensure each SeatAssignment with a donation
  # price override is represented by a dedicated TicketLineItem carrying that
  # override (seat_assignment_id set, ticket_count=1). When the form was built
  # in the legacy aggregated-by-class shape, split an aggregated TLI off the
  # class so totals continue to balance.
  def sync_reserved_seat_price_overrides
    return unless performance&.production&.has_reserved_seating?
    return if exchanging?
    return unless [NEW, PROCESSING, PROCESSED, HOLD].include?(status)

    priced_seats = seats.where.not(price_override: nil).where.not(ticket_class_id: nil)
    return if priced_seats.empty?

    priced_seats.each do |sa|
      next if ticket_line_items.any? { |tli| tli.seat_assignment_id == sa.id }

      # LEGACY: an aggregated-by-class line item (see LegacyAggregateLineItems).
      aggregated = ticket_line_items.detect do |tli|
        tli.ticket_class_id == sa.ticket_class_id && tli.seat_assignment_id.nil? && tli.ticket_count.to_i.positive?
      end
      next if aggregated.nil?

      split_seat_from_aggregate!(aggregated, sa)
    end
  end

  def display_code
    performance.try(:performance_code)
  end

  def description
    performance_s = performance.nil_or.to_short_s
    "#{performance_s} (#{ticket_detail_description})"
  end

  def to_s
    ticket_detail_description
  end

  def preset_line_items
    super
    return if finalized?
      tcs = ticket_line_items.map { |li| li.ticket_class_id }.uniq
      available = performance.ticket_class_allocations.select do |tca|
        tca.available? && tcs.exclude?(tca.ticket_class.id) && tca.ticket_class.web_visible? &&
          tca.ticket_class.resource_available?(performance)
      end.map { |tca| tca.ticket_class }
      available.each { |tc| ticket_line_items.build(:ticket_class => tc, :ticket_count => 0) }
      ticket_line_items.order(:ticket_class_id)
    
  end

  def valid_payment_types_for(current_user)
    valid_payment_types = super
    valid_payment_types -= performance.restricted_payment_types unless performance.nil?
    valid_payment_types
  end

  def ticket_detail_description
    ticket_line_items.select { |tli| !tli.ticket_count.nil? && tli.ticket_count > 0 }.map do |li|
      if (li.ticket_count.nil? ? 0 : li.ticket_count) > 0
        li.to_s
      else
        ""
      end
    end.join(', ')
  end

  # @todo remove when multiple performances for an order are allowed
  def performances
    [performance]
  end

  def associated_theater_id
    if performance.nil?
      super
    else
      performance.production.theater_id
    end
  end

  # True only when every ticket on the order is on a complimentary ticket
  # class. The mailing lists file such orders as comp buyers and a refund of
  # one sends no box-office alert. Until 2026-10 this was true when *any*
  # ticket was complimentary, so a mixed order (one comp, one paid) counted as
  # a comp buyer. An order with no tickets is not complimentary.
  def all_tickets_complimentary?
    flags = ticket_line_items.joins(:ticket_class).pluck('ticket_classes.complimentary')
    flags.any? && flags.all?
  end

  def number_of_tickets
    result = if ticket_line_items.empty?
      0
    else
      ticket_line_items.inject(0) { |sum, li| sum + (li.ticket_count.nil? ? 0 : li.ticket_count) }
             end
    result || 0
  end

  def number_of_seats
    if ticket_line_items.empty?
      0
    else
      ticket_line_items.select do |tli|
        !tli.nil? && !tli.ticket_class.nil? && tli.ticket_class.holds_seats?
      end.inject(0) { |sum, li| sum + (li.ticket_count.nil? ? 0 : li.ticket_count) }
    end
  end

  #
  # Returns a hashmap of each individual ticket with a reference to it's source ticket_line_item
  # and an associated seat.  Used for splitting seats
  #

  def flatten_ticket_line_items
    tickets = []
    adjust_seating_to_match_ticket_line_items
    seat_assignments = seats.map { |sa| sa }
    ticket_line_items.each do |tli|
      tli.ticket_count.times do
        seat = nil
        if tli.seat_assignment_id.present?
          # Per-seat TLI: the association is authoritative. Pull the seat directly
          # out of the pool so later iterations don't double-assign it.
          seat = seat_assignments.find { |sa| sa.id == tli.seat_assignment_id }
          seat_assignments.delete_at(seat_assignments.index(seat)) if seat
        elsif seat_assignments.map { |sa| sa.ticket_class_id }.include?(tli.ticket_class_id)
          # LEGACY: pre-per-seat-TLI reserved orders (seat_assignment_id is NULL).
          # Pool-match by ticket_class_id. Do not remove without auditing
          # historical TicketOrders.
          seat = seat_assignments.select { |sa| sa.ticket_class_id == tli.ticket_class_id }.first
          seat_assignments.delete_at(seat_assignments.index(seat))
        elsif tli.ticket_class&.holds_seats?
          # Log when a seat-holding ticket has no matching seat assignment.
          # A nil seat is the expected state for non-seat (holds_seats=false)
          # tickets, so those don't warn.
          Rails.logger.warn("Order #{id}: Ticket without matching seat assignment for ticket_class_id #{tli.ticket_class_id}")
        end
        item = { source: tli, seat: seat, ticket_class_id: tli.ticket_class_id }
        tickets << item
      end
    end
    tickets
  end

  def self.create_ticket_line_item_for_split(original_ticket_line_item, ticket_class_id, seat_assignment = nil)
    unless seat_assignment.nil?
      seat_assignment.ticket_class_id = ticket_class_id
      seat_assignment.save!
    end
    { source: original_ticket_line_item, seat: seat_assignment, ticket_class_id: ticket_class_id }
  end

  def flatten_payments
    fpayments = {}
    payments.each do |payment|
      if fpayments.key?(payment.payment_type_id)
        fpayments[payment.payment_type_id].amount += payment.amount
      else
        fpayments[payment.payment_type_id] = payment.dup
      end
    end
    fpayments
  end

  # utility routine for ticket splits
  def move_ticket_to_split(tli_hash, split_order, value_per_ticket, original_payments, split_payments)
    source_tli = tli_hash[:source]
    seat = tli_hash[:seat]
    dup_tli = source_tli.dup
    dup_tli.order_id = nil
    dup_tli.ticket_count = 1
    # The moved TLI takes ownership of its split seat (if any). The reversing
    # offset must leave seat_assignment_id NULL so the 1:1 unique index is
    # never violated by the accounting entry left behind on the source order.
    dup_tli.seat_assignment_id = seat&.id
    offset = dup_tli.dup
    offset.ticket_count = -1
    offset.seat_assignment_id = nil
    dup_tli.price_override = value_per_ticket
    dup_tli.generated_from_split = true
    total = dup_tli.price_override

    loop do
      source_payment_key = original_payments.keys[0]
      source_payment = original_payments.values[0]
      unless source_payment.nil?
        credit = [source_payment.amount, total].min
        offset_payment = source_payment.new_offset_payment(credit, 1)
        payments << offset_payment
        if split_payments.key?(source_payment_key)
          split_payments[source_payment_key].amount += offset_payment.new_offset_payment.amount
          split_payments[source_payment_key].number_of_tickets += offset_payment.new_offset_payment.number_of_tickets unless split_payments[source_payment_key].number_of_tickets.nil?
        else
          split_payments[source_payment_key] = offset_payment.new_offset_payment
          # split_payments[source_payment_key] = offset_payment.new_offset_payment

        end
        original_payments.delete(source_payment_key) if (!source_payment.nil? || source_payment.amount == 0) && (original_payments.size > 1)
        total -= credit
      end
      break if total.eql?(0.0)
    end
    dup_tli.order = split_order
    split_order.ticket_line_items << dup_tli
    unless tli_hash[:seat].nil?
      tli_hash[:seat].order_uuid = split_order.uuid
      tli_hash[:seat].save!
      split_order.seats << tli_hash[:seat]
    end
    ticket_line_items << offset
  end

  # split a ticket order into two like orders.  The current order has all its tickets removed
  #
  # params:
  # new_tlis -- an array of hashes from the original order with ticket_line_item and seat (see flatten_ticket_items)
  def split(new_tlis, all_tlis = nil)
    result = [nil, nil]
    TicketOrder.transaction do
      total_transfer_amount = CurrencyUtils.float_to_currency_decimal(total_paid - service_line_items.sum(:amount))
      split_value_per_ticket = CurrencyUtils.float_to_currency_decimal((total_transfer_amount / number_of_tickets).floor(2))
      original_payment_hash = flatten_payments

      order1 = fork_order_into_split
      order2 = fork_order_into_split
      order1_payments = {}
      order2_payments = {}
      remaining_tickets = all_tlis || flatten_ticket_line_items
      # Per-seat TLIs hold a unique seat_assignment_id FK. The source order is
      # losing all its seats (each seat's order_uuid is reassigned to a split
      # order below), so release every FK now — before any dup TLI is saved
      # to a split order — so the 1:1 unique index doesn't reject the dup.
      # The seat→TLI pairings are already captured in remaining_tickets, so
      # clearing the persisted FKs in bulk is safe. The form pairs split rows
      # by index, which may not match each TLI's original FK, so we cannot
      # rely on a per-iteration "release only when seat matches" check.
      ticket_line_items.where.not(seat_assignment_id: nil).update_all(seat_assignment_id: nil)
      # LEGACY safety net: clear any orphan line_items (order_id IS NULL) that
      # hold one of the seat_assignment_ids being moved to a split order.
      # Class swaps used to orphan replaced TLIs with their seat FK intact;
      # they now destroy them (TicketOrder#replace_ticket_line_item) and
      # migration NullifyOrphanLineItemSeatAssignments cleared the backlog,
      # so this should find nothing. Kept in case an unknown path still
      # orphans a seat-holding row. Scoped to seats actually being split.
      seat_ids_to_release = remaining_tickets.map { |t| t[:seat]&.id }.compact
      if seat_ids_to_release.any?
        LineItem.where(order_id: nil, seat_assignment_id: seat_ids_to_release).delete_all
      end
      0
      new_tlis.each do |tli_hash|
        find_index = remaining_tickets.find_index(tli_hash)
        throw "Can't split order because request for seats improperly generated" if find_index.nil?
        move_ticket_to_split(tli_hash, order1, split_value_per_ticket, original_payment_hash, order1_payments)
        remaining_tickets.delete_at(find_index)
      end
      remaining_tickets.each do |tli_hash|
        move_ticket_to_split(tli_hash, order2, split_value_per_ticket, original_payment_hash, order2_payments)
      end
      self.status = SPLIT
      cancel_pending_tasks
      save!
      order1_payments.each_value { |p| order1.payments << p }
      order2_payments.each_value { |p| order2.payments << p }
      order1.print_order_id = nil
      order2.print_order_id = nil
      order1.save!
      order2.save!
      result = [order1, order2]
    rescue ActiveRecord::RecordInvalid => e
      errors.add(:base, "Could not split order: #{e.message}")
      Rails.logger.debug(e)
    end
    result
  end

  # Returns orders that this was split to
  #
  def split_to_orders
    if split?
      TicketOrder.where(split_source_id: id).all
    else
      TicketOrder.where(split_source_id: -1).all
    end
  end

  def performance_code=(string)
    self.performance = Performance.find_by_performance_code(string)
  end

  def number_of_tickets_of_all_payments
    number_of_tickets = payments.to_a.sum { |fpp| fpp.number_of_tickets.nil? ? 0 : fpp.number_of_tickets }
    number_of_tickets = 0 if number_of_tickets.nil?
    number_of_tickets
  end

  def attended?
    [PROCESSED, FULFILLED].include?(status)
  end

  def ticket_quantity_by_class(class_code)
    ticket_line_items.to_a.sum { |li| li.ticket_class.class_code == class_code ? li.ticket_count : 0 }
  end

  def ticket_quantity
    ticket_line_items.sum(:ticket_count)
  end

  def complimentary_ticket_count
    ticket_line_items.select(&:complimentary?).sum(&:ticket_count)
  end

  def royalty_gross
    return BigDecimal('0') if total_paid <= 0

    ticket_total = ticket_line_items.to_a.sum(&:royalty_total)
    if !split? && special_offer_line_item&.special_offer
      ticket_total += special_offer_line_item.special_offer.calculate_royalty_discount(self)
    end
    ticket_total = BigDecimal('0') if ticket_total < 0
    CurrencyUtils.float_to_currency_decimal(ticket_total)
  end

  def ticketing_fee
    super + CurrencyUtils.float_to_currency_decimal(ticket_line_items.to_a.sum { |li|
      li.ticket_class.ticketing_fee * li.ticket_count
    })
  end

  def contains_tickets?
    !ticket_line_items.none? { |li| li.ticket_count > 0 }
  end

  def exchanged_for
    o = Order.where(exchange_source_id: id)
    if o.empty?
      nil
    else
      o.first
    end
  end

  # Largest first; equal amounts keep the order payments are read in (id),
  # which Ruby's unstable sort would not guarantee on its own.
  def create_offset_payments
    sorted = payments.each_with_index.sort { |(a, i), (b, j)| [b.amount, i] <=> [a.amount, j] }.map(&:first)
    service_fee = service_line_items.sum(:amount)
    []
    offsets = sorted.map do |p|
      offset = p.new_exchange_offset_payment
      if service_fee > 0 then
        diff = [-service_fee, offset.amount].max
        offset.amount -= diff
        service_fee += diff
      end
      offset
    end
    offsets.reject { |p| p.amount == 0 }
  end

  def total_ticket_face_value
    a = ticket_line_items.to_a.sum { |line_item| line_item.respond_to?(:total) ? line_item.total : 0 }
    a = 0.0 if a < 0.0
    a
  end

  # Moves the original order's payments onto this order as exchange credits.
  # Each original payment is offset by a negative ExchangePayment on the
  # original and mirrored by a positive one here. With +refund: true+ the
  # price difference is carved out of the offsets and recorded as
  # RefundPayments on the original (returned by this method, unprocessed);
  # otherwise the difference becomes a Carryover write-off or a new charge.
  def begin_exchange!(original_order, refund: false)
    Order.transaction do
      lock_exchange_source!(original_order)
      prepare_exchange_from(original_order)
      # Applied before the offsets are sized so total_due already reflects an offer.
      update_special_offer_line_item_from_code!

      offsets = original_order.create_offset_payments
      refunds = refund ? allocate_exchange_refunds(offsets) : []
      offsets.reject! { |offset| offset.amount.zero? }
      credits = payment_type.build_exchange_offset_payments(offsets, original_order)

      # Offsets, refunds and credits are built unattached and these concats
      # attach them, so a rejected $0 offset is in no order's payments even
      # with has_many_inversing. Chained refund rows are built with their order.
      original_order.payments.concat(offsets, refunds - chained_refund_rows)
      payments.concat(credits)
      settle_exchange_difference!(total_due - credits.sum(&:amount), refund: refund)
      save!
      chained_refund_rows.each(&:save!)
      refunds
    end
  end

  def transition_processing_to_exchanging!
    transition_processing_to_processing!
  end

  # Checks, release the original, then charge and save (refunded if that fails).
  def transition_exchanging_to_processed!
    Order.transaction do
      original_order = exchange_source
      lock_exchange_source!(original_order)
      self.status = Order::PROCESSED
      set_email_confirmation
      payments.reload
      difference_payment = checked_exchange_difference_payment
      original_order.status = Order::EXCHANGED
      original_order.release_tickets!
      original_order.save!
      charge_difference_and_save!(difference_payment)
    end
  end

  def exchange_and_process_from!(original_order)
    Order.transaction do
      begin_exchange!(original_order)
      transition_exchanging_to_processed!
    end
  end

  def convert_to_donation!
    raise "Order is not convertible to a donation" unless convertible_to_donation?

    Order.transaction do
      donation_amount = total_paid

      donation = DonationOrder.new(
        address: address,
        payment_type: payment_type,
        theater: theater,
        campaign: performance&.production&.name,
        production_id: performance&.production_id,
        status: Order::PROCESSED
      )
      donation.donation_line_items.build(amount: donation_amount)
      donation.save!

      payments.each { |payment| payment.update!(order_id: donation.id) }

      unassign_seats
      ticket_line_items.each { |tli| tli.destroy! }

      self.status = Order::CANCELED
      self.notes = [notes, "Converted to Donation Order ##{donation.id}"].compact.join("\n")
      save!

      donation
    end
  end

  def queue_house_count_refresh
    return if performance_id.nil?
    return unless destroyed? || saved_change_to_status?

    Resque.enqueue(CalculateHouseCountsJob, performance_id)
  end

  def release_tickets!
    ticket_line_items.each { |ti| ti.destroy }
    unassign_seats
    payments.each { |p| p.release_tickets! }
  end

  def reservation_date
    performance.performance_date
  end

  def all_line_items
    super + ticket_line_items
  end

  # for form processing
  def production_code=(string)
    @production_code = string
  end

  def production_code()
    performance.try(:production).try(:production_code) || @production_code
  end

  def performance_code=(string)
    self.performance = Performance.find_by_performance_code(string)
  end

  def performance_code()
    performance.try(:performance_code)
  end

  def unique_line_items(reload_line_items = false)
    (super +
        ticket_line_items
    ).uniq
  end

  def production_ticket_class_from_offer(offer)
    performance.production.ticket_classes.select { |tc| tc.class_code == offer.use_ticket_class_code }.first
  end

  # The flex pass or membership offer this order is paid with, or nil when it
  # is not paid with a pass. Falls back to the pass code the patron entered,
  # since the pass payment is built only at checkout.
  def redeeming_pass_offer
    case payment_type
    when FlexPassPaymentType
      paid_with_flexpass&.flex_pass_offer
    when MembershipPaymentType
      membership = membership_payments.first&.membership || Membership.find_by_member_code(member_code)
      membership&.membership_offer
    end
  end

  def create_default_service_fees(for_production = nil)
    if !for_production.nil?
      for_production.service_item_templates_new.each do |template|
        service_line_items.build(template.attributes_for_service_item)
      end
    elsif !performance.nil?
      performance.production.service_item_templates_new.each do |template|
        service_line_items.build(template.attributes_for_service_item)
      end
    end
    service_line_items
  end

  def create_exchange_service_fees(original_order)
    templates = []

    templates = if original_order.exchange_source.nil?
      original_order.performance.production.service_item_templates_first_exchange
    else
      original_order.performance.production.service_item_templates_addl_exchange
                end
    templates.each do |template|
      service_line_items.build(template.attributes_for_service_item)
    end
    service_line_items
  end

  # Alter altering tickets, seating tags must be adjusted if necessary
  #
  # @new_tlis -- Can be either an array of newly created ticket_line_items or s single ticket_line_item
  # @old_tlis -- Can be either an array of previous  ticket_line_items or s single ticket_line_item
  #
  # Notes:
  #   If either new_tlis or old_tlis are nil, then the seating is forced to match the existing ticket line items ticket assignments blindly.
  def adjust_seating_to_match_ticket_line_items(new_tlis = nil, old_tlis = nil)
    return unless performance.production.has_reserved_seating?
      # Reserved-seating orders now maintain 1 TicketLineItem per SeatAssignment
      # via TicketLineItem#seat_assignment_id. When that invariant holds there is
      # nothing to reconcile — the association itself guarantees the pairing.
      # Non-seat (holds_seats=false) TLIs never carry a seat and don't break
      # the invariant.
      if ticket_line_items.any? && ticket_line_items.all? { |tli| tli.seat_assignment_id.present? || !tli.ticket_class&.holds_seats? }
        return
      end

      # LEGACY: pre-per-seat-TLI reserved orders (TicketLineItem#seat_assignment_id is NULL).
      # Do not remove without auditing historical TicketOrders.
      {}
      if new_tlis.nil?
        tli_ticket_class_ids = Set.new(ticket_line_items.map { |tli| tli.ticket_class_id })
      else
        new_tlis = [new_tlis] unless new_tlis.is_a?(Array)
        tli_ticket_class_ids = Set.new(new_tlis.map { |tli| tli.ticket_class_id })
      end
      seat_ticket_class_ids = Set.new(seats.map { |s| s.ticket_class_id })

      if old_tlis.nil?
        tc_ids_for_reassign = seat_ticket_class_ids - tli_ticket_class_ids
        ticket_line_items.select { |tli| tc_ids_for_reassign.include?(tli.ticket_class_id) }
      else
        old_tlis = [old_tlis] unless old_tlis.is_a?(Array)
        tc_ids_for_reassign = Set.new(old_tlis.map { |tli| tli.ticket_class_id })
      end
      tc_ids_to_fix = tli_ticket_class_ids - seat_ticket_class_ids # ticket_class_ids that don't exist in seat
      new_tlis = ticket_line_items.select { |tli| tc_ids_to_fix.include?(tli.ticket_class_id) } if new_tlis.nil?

      tc_id_pool = []
      new_tlis.each do |tli|
        tli.ticket_count.times do
          tc_id_pool.push(tli.ticket_class_id)
        end
      end

      seats.select { |sa| tc_ids_for_reassign.include?(sa.ticket_class_id) }.each do |seat_assignment|
        seat_assignment.ticket_class_id = tc_id_pool.pop
      end
    
  end

  # Swap old_li for new_li (a class change: pass redemption, ticket-class
  # special offer). The new line item takes over the old one's seat, keeping
  # the one-TLI-per-seat pairing. A persisted old row is destroyed first:
  # has_many#delete would only null its order_id, leaving an orphan that holds
  # the seat's unique FK and blocks the seat's next sale; and on a persisted
  # order `<<` inserts new_li at once, which the index would reject while the
  # old row still holds the seat.
  #
  # The seat also takes the new class (reclass_seat_for), so seat and line
  # item agree: the admin order form posts each reserved seat's line item with
  # the seat's ticket_class_id, and would otherwise revert the swap on save.
  def replace_ticket_line_item(old_li, new_li)
    new_li.seat_assignment_id = old_li.seat_assignment_id
    if old_li.persisted?
      ticket_line_items.destroy(old_li)
    else
      ticket_line_items.delete(old_li)
    end
    ticket_line_items << new_li
    reclass_seat_for(new_li)
  end

  protected

  def fork_order_into_split
    result = dup
    # Each split order gets its own ticket token (unique index); DigitalTicketable
    # issues a new one on save if the copy is still digital.
    result.assign_attributes(uuid: SecureRandom.uuid, ticket_token: nil)
    result.do_not_create_tasks = true
    result.split_source_id = id
    tasks.each { |task| result.tasks << task.dup }
    result
  end

  def refund_line_items(reversing_entries)
    reversing_entries.each { |e| ticket_line_items << e }
    super(reversing_entries)
  end

  def transition_new_to_fulfilled!(redirect_to = nil)
    redirect_to = transition_new_to_processed!(redirect_to)
    transition_processed_to_fulfilled!(redirect_to)
  end

  def transition_processing_to_processing!(redirect_to = nil)
    transition_new_to_processing!(redirect_to)
  end

  def transition_processing_to_hold!(redirect_to = nil)
    transition_new_to_hold!(redirect_to)
  end

  def transition_new_to_hold!(redirect_to = nil)
    self.status = Order::HOLD
    save!
    redirect_to
  end

  def transition_processed_to_fulfilled!(redirect_to = nil)
    # Queue the print job - status will be changed to FULFILLED by the job on success
    batch_id = PrintingService.print_order(id, batch_type: :individual)
    Rails.logger.info("Order #{id} queued for printing in batch #{batch_id}")

    # NOTE: We do NOT call super here because the PrintBatchJob will mark the order
    # as FULFILLED after successful printing. This prevents orders from being marked
    # as fulfilled when printing fails.
    redirect_to
  end

  def transition_fulfilled_to_fulfilled!(redirect_to = nil)
    transition_processed_to_fulfilled!(redirect_to)
  end

  def transition_fulfilled_to_unclaimed!(redirect_to = nil)
    # Unclaimed keeps fulfilled_via, so staff can still see whether the order
    # had been scanned or printed; only the time is cleared.
    self.fulfilled_at = nil
    transition_processed_to_unclaimed!(nil)
  end

  def transition_processed_to_unclaimed!(redirect_to = nil)
    unclaimed!
  end

  def set_defaults
    ticket_line_items.each { |tli| tli.order = self if tli.order.nil? }
  end

  # Renamed back to set_tasks_after_save so the Order after_save callback
  # reaches it again — commit 517b2511 renamed it to set_tasks_on_save,
  # which silently disconnected reminder and followup creation.
  def set_tasks_after_save
    super
    return unless do_not_create_tasks.nil? && saved_change_to_status?

    case status
    when PROCESSED
      create_reminder_task
    when FULFILLED
      create_performance_followup_task
    end
  end

  def create_reminder_task
    # Historically this guard used || which both neutered the
    # do_not_create_tasks check and sent reminders even when the performance
    # suppressed notifications — the && form here is a deliberate behavior fix.
    return unless do_not_create_tasks.nil? && contains_tickets? && !performance.suppress_notification

    day_before = performance.performance_date.to_datetime - 1.day
    unless day_before - 1.day < Time.now
      tasks << OutreachTask.new(:execute_at => day_before,
                                :method_symbol => :performance_reminder)
    end
  end

  def create_receipt_task
    unless performance.suppress_notification || suppress_receipt? || !do_not_create_tasks.nil? || performance.performance_date < Date.current
      tasks << OutreachTask.new(:execute_at => Time.now + 5.minutes,
                                :method_symbol => :ticket_confirmation)
    end
    if !Rails.configuration.x.email_address.nil? && Rails.configuration.x.email_address['wheelchair_conversion_notifications'].present? && wheelchair_requested?
      tasks << NotificationTask.new(:execute_at => Time.now + 15.minutes,
                                    :notifications => Rails.configuration.x.email_address['wheelchair_conversion_notifications'],
                                    :method_symbol => :wheelchair_conversion_alert)
    end
    super
  end

  # Asks the box office to destroy the printed tickets of a refunded fulfilled
  # order. An all-comp order is skipped. A $0 payment is not the test: tickets
  # paid by a third party book $0 at sale time and still get the alert.
  def create_notify_refund_task
    unless Rails.configuration.x.email_address.nil? || !do_not_create_tasks.nil? || all_tickets_complimentary?
      tasks << NotificationTask.new(:execute_at => Time.now, :notifications => [Rails.configuration.x.email_address['box_office'], Rails.configuration.x.email_address['supervisor_notifications']].join(','),
                                    :method_symbol => :refunded_fulfilled_item_alert)
    end
    super
  end

  # Picks the post-show followup a fulfilled order earns and schedules it for the
  # Monday after the performance's week. How the seat was paid for does not enter
  # into it: whoever sat in the house hears from us afterwards.
  #
  # Until 2026-08 a fourth branch sent flex pass redemptions to a
  # :flex_pass_followup task. No mailer template of that name ever existed, so all
  # 3,157 of those tasks burned through their attempts and were cancelled without
  # sending -- pass holders, who attend more often than anyone, were the only
  # patrons silently cut out of the post-show survey. Redeeming a pass now falls
  # through to the same followup any other attendee gets.
  #
  # Buying a pass is a different event and still sends nothing: FlexPassOrder
  # creates only its :flexpass_confirmation receipt and has no performance to
  # follow up on.
  def create_performance_followup_task
    return unless do_not_create_tasks.nil?
    return unless contains_tickets? && !performance.suppress_notification &&
                  performance.production.use_ticket_email_templates?

    followup = if address.current_member?
                 :member_followup
               elsif address.first_time_paying?(self)
                 :first_time_followup
               else
                 :standard_followup
               end

    tasks << OutreachTask.new(execute_at: performance.performance_date.end_of_week + 1.day,
                              method_symbol: followup)
  end

  def suppress_receipt?
    performance.suppress_notification || ticket_line_items.map do |tli|
      tli.ticket_class.suppress_receipt?
    end.all?
  end

  # Destroy (not has_many#delete) so a zero-count row is removed rather than
  # orphaned with order_id NULL while still holding its unique seat FK.
  def remove_empty_ticket_lines
    ticket_line_items.to_a.each do |li|
      ticket_line_items.destroy(li) if li.ticket_count == 0 && li.persisted?
    end
  end

  private

  # After a swap, write the line item's class (and its price override, when
  # TicketLineItem#keeps_price_override? lets the line item keep one) onto
  # the seat it took over. update_all: the seat row is not autosaved
  # with the order, and no seat callback applies to a class change. Any copy
  # of the seat already loaded on this order is updated to match.
  def reclass_seat_for(new_li)
    return if new_li.seat_assignment_id.nil?

    price_override = new_li.keeps_price_override? ? new_li.price_override : nil
    attrs = { ticket_class_id: new_li.ticket_class_id, price_override: price_override }
    SeatAssignment.where(id: new_li.seat_assignment_id).update_all(attrs)
    loaded = [new_li.association(:seat_assignment).target, *(seats.loaded? ? seats.target : [])]
    loaded.compact.select { |sa| sa.id == new_li.seat_assignment_id }.each do |sa|
      sa.assign_attributes(attrs)
      sa.clear_attribute_changes(attrs.keys)
    end
  end

  def set_ticket_classes_using_offer(offer)
    pass_class = production_ticket_class_from_offer(offer)
    return if pass_class.nil?

    # Iterate a snapshot: replacing items mutates the association's target,
    # and walking it live skips items and re-swaps the new ones. Items already
    # in the pass class are skipped: this before_validation runs more than
    # once per transition (valid? before the charge, then save!), and a
    # re-swap would price them from the pass class rather than the ticket.
    ticket_line_items.to_a.each do |li|
      next if li.ticket_class_id == pass_class.id

      new_line_item = pass_redemption_line_item(li, pass_class)
      replace_ticket_line_item(li, new_line_item)
      adjust_seating_to_match_ticket_line_items(new_line_item, li)
    end
  end

  # line_item's replacement in the pass class. A pass charges the lesser of the
  # ticket's price and the pass class price (PassPaymentType.applicable_price,
  # which also sizes the pass payment), so the replacement overrides the pass
  # class price whenever that differs. A donation pass class always carries it.
  def pass_redemption_line_item(line_item, pass_class)
    price = PassPaymentType.applicable_price(line_item, pass_class)
    keeps_price = pass_class.ticket_type == TicketClass::DONATION || price != pass_class.ticket_price
    TicketLineItem.new(ticket_class: pass_class, ticket_count: line_item.ticket_count,
                       price_override: keeps_price ? price : nil)
  end

  # Order#transition_to! hooks. A failed transition must hand the form back
  # what the user submitted, not the pass class line items
  # set_tickets_for_pass_redemption swapped in. The snapshot holds the
  # in-memory objects (unsaved edits included); the transaction rollback
  # restores their new_record/destroyed/id state.
  def snapshot_before_transition
    @line_items_before_transition = ticket_line_items.to_a
  end

  def restore_snapshot_after_failed_transition
    return if @line_items_before_transition.nil?

    association(:ticket_line_items).target = @line_items_before_transition
    # reclass_seat_for updated the loaded seats in memory; the rollback
    # undoes only their rows, so reload them.
    seats.reset if seats.loaded?
    discard_transition_snapshot
  end

  def discard_transition_snapshot
    @line_items_before_transition = nil
  end

  def update_attendance_record
    return unless saved_change_to_status?
      begin
        case status
        when Order::FULFILLED
          production.addresses << address unless production.addresses.exists?(address.id)

        when Order::REFUNDED, Order::UNCLAIMED
          address.productions.delete(production) if is_unique_visit?
        end
      rescue StandardError => e
        Rails.logger.error "Failed to update attendee status for order #{id}: #{e.message}"
        Rails.logger.error "Backtrace:\n#{e.backtrace.join("\n")}"
      end
    
  end

  def reverse_source_exchange_payments
    exchange_source.payments.select { |p| p.can_cancel? }.each do |p|
      p.destroy!
    end
    exchange_source.status = Order::PROCESSED
    exchange_source.save!
  end

  def is_unique_visit?(prod = nil)
    prod ||= production
    TicketOrder.joins(:performance).where("performances.production_id = ? and orders.id != ? and orders.status = ? and orders.address_id = ?",
                                          prod.id,
                                          id,
                                          Order::FULFILLED,
                                          address_id).count == 0
  end

  def set_tickets_for_pass_redemption
    return unless status_changed? && status == Order::PROCESSED
      if paid_with_flexpass?
        flex_pass = paid_with_flexpass
        offer = flex_pass.flex_pass_offer
        set_ticket_classes_using_offer(offer)
      end
      return unless paid_with_membership?
        membership = Membership.find_by_member_code(member_code)
        offer = membership.membership_offer
        set_ticket_classes_using_offer(offer)
        ticket_line_items
      
    
  end

  def debug_logger
    @@debug_logger ||= Logger.new("#{Rails.root.join("log/debug.log")}")
  end

  def set_theater
    self.theater_id = associated_theater_id
  end
end

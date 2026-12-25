module OrdersHelper
  SWIPE_REGEX = /^%(?<FC>.)\$(?<PAN>\d{1,19}+)\^(?<NM>.{2,26})\^@(?<YY>\d{0,2}|\^)(?<MM>\d{0,2}|\^)(?<SC>\d{0,3}|\^)(?<DD>.*)\?;(?<PAN>\d{1,19}+)=(?<YY>\d{0,2}|\^)(?<MM>\d{0,2}|\^)(?<SC>\d{0,3}|\^)(?<DD>.*)\?/

  # Appended to the success notice when the order was paid but an additional
  # donation made with it failed (Order#additional_donation_failures).
  DONATION_NOT_PROCESSED_MESSAGE = 'Your additional donation could not be processed; ' \
                                   'the box office will follow up with you.'.freeze

  # Payment and validation errors whose text the patron must read to finish checkout.
  PATRON_FACING_ERRORS = [InvalidCreditCard, CannotProcessPayment, ActiveRecord::RecordInvalid, Stripe::CardError].freeze

  # The button labels that fulfill an order, in lower case.
  FULFILL_BUTTON_LABELS = ['fulfill', 'print tickets'].freeze

  def convert_button_label_to_state(button_label)
    case button_label.downcase
    when 'checkout', 'review order', 'assign seats'
      Order::PROCESSING
    when 'place order', 'order tickets', 'make a donation', 'order flexpass', 'make a pledge'
      Order::PROCESSED
    when 'hold'
      Order::HOLD
    when *FULFILL_BUTTON_LABELS
      Order::FULFILLED
    when 'update note'
    else
      raise "Don't know what to do with button '#{button_label}'"
    end
  end

  def validate_web_order(order)
    begin
      raise 'Email required' if order.address&.email.blank?
      raise 'Name required' if order.address&.full_name.blank?

      # Front-end ticket orders must anchor on at least one seat-holding
      # (holds_seats) ticket, on both reserved-seating and general-admission
      # performances. Non-holds classes (e.g. ASSIST captioning-tablet
      # reservations) are add-ons; an add-on-only order may only be placed
      # through the box office, which does not run this validation.
      if order.is_a?(TicketOrder) &&
         order.number_of_tickets.positive? && order.number_of_seats.zero?
        raise 'Your order must include at least one seated ticket'
      end

      # Backend (non-web-visible) classes may only be sold by users with the
      # ability. The reserve endpoint blocks seated tickets; this closes the
      # remaining paths (non-seat add-ons and GA nested attributes), which
      # arrive as ticket_line_items_attributes in the checkout POST.
      if order.is_a?(TicketOrder)
        backend_item = order.ticket_line_items.find do |tli|
          tli.ticket_class && !tli.ticket_class.web_visible?
        end
        if backend_item && !can?(:view_backend_classes, TicketClassAllocation)
          raise "Ticket type #{backend_item.ticket_class.class_name} is not available for online purchase"
        end
      end

      unless order.payment_type.is_a? PassPaymentType
        if order.address&.line1.blank? || order.address&.city.blank? || order.address&.state.blank? || order.address&.zipcode.blank?
          raise 'Billing address incomplete'
        end
        raise 'Phone number required' if order.address&.phone.blank?
      end
      if order.payment_type.is_a?(CreditCardPaymentType) && order.credit_card_number.present?
        raise 'Credit card type required' if order.credit_card_type.blank?
        raise 'Credit card verification number required' if order.credit_card_verification_number.blank?
      end
    rescue RuntimeError => e
      rescue_error(e)
      return false
    end
    result = true
    unless order.errors.empty?
      flash[:error] = order.errors.first.full_message
      result = false
    end
    result
  end

  def update_order_notes_from_params(order, order_params)
    order.hold_under = order_params[order.class.name.underscore.to_sym][:hold_under]
    order.notes = order_params[:notes]
  end

  def common_params
    [:special_offer_code, :hold_under, :payment_type_id, :credit_card_type, :additional_donation, :additional_donation_for_other,
     :credit_card_number, :credit_card_expiration_month, :credit_card_expiration_year,
     :credit_card_verification_number, :credit_card_swipe, :credit_card_confirmation_code,
     :flex_pass_code, :member_code, :check_number, :add_to_email_list, :marketing_source, :notes, :status,
     {
       address_attributes: %i[full_name email phone line1 line2 city state zipcode],
       service_line_items_attributes: %i[id description facility_fee amount _destroy suppress_for_pass_payments]
     }]
  end

  def set_payment_accessors_from_params(order, order_params)
    order.special_offer_code = order_params[:special_offer_code]
    order.additional_donation = order_params[:additional_donation]
    order.additional_donation_for_other = order_params[:additional_donation_for_other]
    order.credit_card_number = order_params[:credit_card_number]
    order.credit_card_type = order_params[:credit_card_type]
    order.credit_card_expiration_year = order_params[:credit_card_expiration_year]
    order.credit_card_expiration_month = order_params[:credit_card_expiration_month]
    order.credit_card_verification_number = order_params[:credit_card_verification_number]
    order.credit_card_confirmation_code = order_params[:credit_card_confirmation_code]
    order.credit_card_swipe = order_params[:credit_card_swipe]
    order.flex_pass_code = order_params[:flex_pass_code]
    order.member_code = order_params[:member_code]
    order.check_number = order_params[:check_number]
  end

  # prep order for status change.
  # Returns true if order converted with no errors, false if processing interrupted
  # Params:
  # @order           [Order]  Order object to alter
  # @change_to_state [String] Transition state as defined in order.rb (Order::PROCESSING, etc)
  #
  # @return true if state change succeeded, false if not.  errors are stored in order object
  def process_order(order, change_to_state)
    Rails.logger.info("Transitioning order #{order.id.nil? ? '(new)' : order.id} to #{change_to_state}")
    begin
      if order.credit_card_swipe.present?
        parsed = order.credit_card_swipe.scan(SWIPE_REGEX)[0]
        order.address.full_name = parsed[4] + ' ' + parsed[2]
        order.credit_card_expiration_year = parsed[5]
        order.credit_card_expiration_month = parsed[6]
        order.credit_card_number = parsed[1]
      end
      order.regularize_credit_card_expiration
      order.transition_to!(change_to_state)
    rescue StandardError => e
      if order.errors.empty?
        rescue_error(e)
      else
        flash[:error] = order.errors.first.full_message
      end
      return false
    end

    # Special message for ticket orders being fulfilled (print queued asynchronously)
    if change_to_state == Order::FULFILLED && order.is_a?(TicketOrder)
      flash[:notice] = 'Print request submitted. Order will be marked as Fulfilled after successful printing.'
    elsif order.finalized?
      flash[:notice] = "Order was successfully #{order.status_display.downcase}"
      flash[:notice] += ". #{DONATION_NOT_PROCESSED_MESSAGE}" if order.additional_donation_failures.any?
    end
    true
  end

  def rescue_error(e)
    case e
    when InvalidCreditCard
      flash[:error] = "The credit card you entered was invalid. Reason: #{e.message}"
    when CannotProcessPayment
      flash[:error] = "There was an error while processing your credit card. #{e.message}"
    when ActiveRecord::RecordInvalid
      flash[:error] = "There was an error creating your order. #{e.message}"
    else
      # Anything not written for the patron (a bug, a database or gateway
      # failure) is shown to logged-in staff only.
      flash[:error] = patron_facing_error?(e) || current_user ? e.message : ApplicationController::GENERIC_ERROR_MESSAGE
      Rails.logger.error "There was an error creating order. #{e.message}"
      Rails.logger.debug e.backtrace.join("\n")
    end
  end

  # The Exceptions module holds the membership pass and seating rules. A plain
  # RuntimeError is a deliberate `raise 'message'`, unless it wraps an
  # unexpected error and quotes its text (MembershipOrder does).
  def patron_facing_error?(error)
    return true if PATRON_FACING_ERRORS.any? { |type| error.is_a?(type) } || error.class.module_parent == Exceptions

    error.instance_of?(RuntimeError) && (error.cause.nil? || patron_facing_error?(error.cause))
  end

  # The payment types a billing form offers: what this user may take for the
  # order, narrowed to +allowed_payment_types+ when the page passes a list
  # (Exchange, Add to Order).
  def payment_types(order, allowed_payment_types = nil, front_end_only = true)
    PaymentType.restrict_to(payment_types_for(order, front_end_only), allowed_payment_types)
  end

  def payment_text_for(order)
    case order.payment_type
    when CreditCardPaymentType
      "This amount will be charged to your #{order.credit_card_type} ending in #{order.credit_card_number[-4..]}."
    when MembershipPaymentType
      'This order will be applied to your membership.'
    when FlexPassPaymentType
      "You are using flex pass #{order.flex_pass_code}."
    end
  end

  # Confirm page line for a pass-paid order with a donation: the pass covers
  # the tickets and the donation goes on the card (Order#build_additional_donation_order).
  def pass_donation_charge_text(order)
    return unless order.payment_type.is_a?(PassPaymentType)

    donation = [order.additional_donation, order.additional_donation_for_other].sum(&:to_d)
    return unless donation.positive?

    "Your #{order.payment_type.pass_name} covers the tickets; #{number_to_currency(donation)} will be charged " \
      "to your card ending #{order.credit_card_number.to_s.last(4)}."
  end

  def special_feature_footnotes_for(performance, footnotes)
    text = ''
    performance.active_special_features.each do |feature|
      idx = footnotes.find_index(feature.short_name)
      text <<= raw "<sup>[#{idx + 1}]&nbsp;</sup>" unless idx.nil?
    end
    custom_key = performance.custom_footnote_key
    unless custom_key.nil?
      idx = footnotes.find_index(custom_key)
      text <<= raw "<sup>[#{idx + 1}]&nbsp;</sup>" unless idx.nil?
    end
    text
  end
end

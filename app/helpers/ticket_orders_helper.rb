module TicketOrdersHelper
  include ::OrdersHelper

  def set_exchange_service_fees_for_order(order)
    # order.performance.production.service_item_templates_new.each do |template|
    #  sli = ServiceLineItem.new(template.attributes_for_service_item)
    #  sli.order = @ticket_order
    #  order.service_line_items << sli
    # end
  end

  def create_ticket_order_for_performance(performance)
    available_ticket_classes = performance.ticket_class_allocations.select do |tca|
      tca.available
    end.map { |tca| tca.ticket_class }.select { |tc| tc.web_visible && tc.resource_available?(performance) unless tc.nil? }
    order = performance.orders.build(status: Order::NEW)
    order.status = Order::NEW
    order.address = Address.new
    order.uuid = SecureRandom.uuid if order.uuid.blank?
    # Public checkout preselects a digital ticket where the venue offers one;
    # from here on the form posts the buyer's choice back.
    order.digital_ticket = true if performance.production.venue&.offers_digital_tickets?
    available_ticket_classes.each { |tc| order.ticket_line_items.build(ticket_class: tc) }
    @order = order
  end

  def preset_line_items_for_display(order)
    tcs = order.ticket_line_items.map { |li| li.ticket_class_id }.uniq
    available = order.performance.ticket_class_allocations.select do |tca|
      !tca.ticket_class.nil? && tca.available? && tcs.exclude?(tca.ticket_class.id) && tca.ticket_class.web_visible? &&
        tca.ticket_class.resource_available?(order.performance)
    end.map { |tca| tca.ticket_class }
    available.each { |tc| order.ticket_line_items.build(ticket_class: tc, ticket_count: 0) }
    order.ticket_line_items.order(:ticket_class_id)
    order
  end

  def ticket_order_common_params
    common_params + [:production_code, :performance_code, :special_request, :digital_ticket,
                     { ticket_line_items_attributes: %i[id ticket_class ticket_class_id ticket_class_code ticket_count price_override seat_assignment_id _destroy] }]
  end

  # Where an order's tickets wait, finishing "...available for pickup under
  # your name ". Address and pickup window are both optional facts, so the
  # clause is built from whichever are set and still reads cleanly when
  # neither is ("at our box office"). The house's own address and window are
  # used only at the home location (or when the order has no location); an
  # away location speaks for itself.
  def ticket_pickup_place(order)
    info = visit_information(order)
    location = info.location
    if away_location?(location)
      lead = "at the #{info.pickup_point} at #{location.name_in_sentence}"
      lead += ", #{location.full_address}" if location.full_address.present?
      [lead, location.pickup_window_text.presence].compact.join(' ')
    else
      details = []
      details << "at #{theater_info.full_address}" if theater_info.full_address.present?
      details << theater_info.pickup_window_text if theater_info.pickup_window_text.present?
      ["at our #{info.pickup_point}", *details].join(' ')
    end
  end

  # Where in-person sales happen for an order's performance, without the
  # closing period: "at our theater, located at <house address>" at home,
  # "at <location name>, located at <address>" elsewhere.
  def in_person_sales_place(order)
    location = visit_information(order).location
    name, address = if away_location?(location)
                      [location.name_in_sentence, location.full_address]
                    else
                      ['our theater', theater_info.full_address]
                    end
    address.present? ? "at #{name}, located at #{address}" : "at #{name}"
  end

  private

  def away_location?(location)
    location.present? && !location.home?
  end
end

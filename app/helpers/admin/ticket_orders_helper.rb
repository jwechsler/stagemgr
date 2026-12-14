module Admin::TicketOrdersHelper
  include ::TicketOrdersHelper

  # Most door scans the order page lists, newest first.
  ORDER_PAGE_SCAN_LIMIT = 20

  FULFILLMENT_CHANNEL_LABELS = { digital: 'Digital ticket', paper: 'Paper ticket' }.freeze

  def order_production_status
    order_production.nil? ? '' : order_production.status
  end

  # "Fulfilled: Digital ticket, 12/11/26 07:31pm (North door)", or nil when the
  # order was never fulfilled. An Unclaimed order keeps its channel but not its
  # time, and reads "Was fulfilled" so it is not taken as fulfilled now.
  def ticket_order_fulfillment_line(ticket_order)
    method = ticket_order.fulfillment_method
    return nil if method.nil?

    prefix = ticket_order.unclaimed? ? 'Was fulfilled' : 'Fulfilled'
    line = "#{prefix}: #{FULFILLMENT_CHANNEL_LABELS.fetch(method)}"
    return line if ticket_order.fulfilled_at.nil?

    line += ", #{ticket_order.fulfilled_at.to_formatted_s(:short_date_and_time)}"
    device_name = method == :digital ? admitting_device_name(ticket_order) : nil
    device_name.present? ? "#{line} (#{device_name})" : line
  end

  # The fulfilment line repeats the Door scans table for an order that is
  # currently fulfilled digitally, so it shows only when it adds something:
  # paper, Unclaimed ("Was fulfilled"), or a digital order with no scans listed.
  def show_fulfillment_line?(ticket_order, recent_scans)
    return true if recent_scans.empty? || ticket_order.unclaimed?

    ticket_order.fulfillment_method != :digital
  end

  # The order's most recent door scans with their devices preloaded.
  def ticket_order_recent_scans(ticket_order)
    ticket_order.ticket_scans.includes(:scanner_device)
                .order(scanned_at: :desc, id: :desc)
                .limit(ORDER_PAGE_SCAN_LIMIT)
  end

  private

  def admitting_device_name(ticket_order)
    ticket_order.ticket_scans.admitted.includes(:scanner_device)
                .order(scanned_at: :desc).first&.scanner_device&.name
  end
end

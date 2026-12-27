require 'json'
require 'cgi'

# Sends a TicketOrder to the tktprint service: payload assembly plus the
# create (POST /orders.json) and reprint (PUT /orders/:id/reprint.json) API
# calls. Extracted verbatim from TicketOrder.
module TktprintPrintable
  extend ActiveSupport::Concern

  def send_to_printer(batch_id, batch_sequence = nil)
    # DEPRECATED: Use send_to_printer_api instead
    # This method is deprecated and kept only for backward compatibility
    Rails.logger.warn("DEPRECATED: send_to_printer is deprecated, use send_to_printer_api instead")
    send_to_printer_api(batch_id, batch_sequence)
  end

  # Sends the order to printer's tktprint service and returns the tktprint
  # order id. An order this same service printed before is reprinted by its
  # print_order_id (see reprint_on?); any other order is created fresh, and the
  # new id is returned for the caller to save with printer.handle.
  # Returns nil without sending when the printer has no service configured.
  def send_to_printer_api(batch_id, batch_sequence = nil, printer = TicketPrinters.default)
    raise ArgumentError, "batch_id is required" if batch_id.blank?

    batch_sequence ||= 1

    return unless printer.configured?

    client = TicketPrintClient.new(printer)

    return reprint_existing_order(batch_id, batch_sequence, client) if reprint_on?(printer)

    # Otherwise, create a new order in tktprint
    order_payload = build_tktprint_payload(batch_id, batch_sequence)

    # Send to tktprint API and return the tktprint order ID
    send_order_to_tktprint_api(order_payload, client)
  end

  # True when print_order_id was issued by the same tktprint service printer
  # sends to, so it can be reprinted by id. Services are compared by resolved
  # URL, not handle: the default printer and a named printer that shares its
  # service are the same tktprint. An id from any other service means nothing
  # there (the venue's printer changed, or the order was exchanged to
  # another venue), so the order is sent fresh instead.
  def reprint_on?(printer)
    return false if print_order_id.blank?

    # A nil print_service is the legacy path, not dead code: orders printed
    # before the column existed were all printed on the default service.
    # A handle this environment no longer defines (a printer removed from the
    # file, or a production data pull) is an unknown service, never the
    # default's: its id must not be replayed anywhere.
    issuer = print_service.blank? ? TicketPrinters.default : TicketPrinters.named(print_service)
    issuer.present? && issuer.service == printer.service
  end

  private

  # Assembles the print payload. All string values are restricted to the
  # Latin-1 repertoire via PrinterTextSanitizer before serialization — the
  # Boca printer cannot render characters outside its Latin-1 code page.
  def build_tktprint_payload(batch_id, batch_sequence)
    # Build customer name. Sanitize before parsing: an emoji or other
    # non-Latin-1 token makes Namae fail to parse and the ticket would
    # otherwise print with a blank name.
    printable_name = PrinterTextSanitizer.sanitize(hold_under.presence || address.full_name)
    cleaned_name, f_name, _, l_name = Address.parse_name(printable_name)
    if cleaned_name == address.full_name
      use_last_name = address.last_name
      use_first_name = address.first_name
    else
      use_last_name = l_name
      use_first_name = f_name
    end

    # Build credits
    credit_1 = nil
    credit_2 = nil
    if performance.production.credit_lines.present?
      credit_lines = performance.production.credit_lines.split("\n")
      credit_1 = credit_lines[0] unless credit_lines.nil?
      credit_2 = credit_lines[1] unless credit_lines.size < 2
    end

    # Calculate visible amount (excluding line items with hide_pricing=true)
    visible_amount = 0
    unique_line_items.select { |li| !li.special_offer_id.nil? || li.ticket_count > 0 }.each do |oli|
      next if oli.is_a?(TicketLineItem) && oli.ticket_class&.hide_pricing

      visible_amount += oli.receipt_total
    end

    # Build main order payload
    order_payload = {
      last_name: use_last_name,
      first_name: use_first_name,
      performance_code: performance_code,
      venue: CGI.unescapeHTML(performance.production.venue.name.to_s),
      theater: CGI.unescapeHTML(theater.name.to_s),
      title: CGI.unescapeHTML(performance.production.name.to_s),
      credit_1: credit_1 ? CGI.unescapeHTML(credit_1) : nil,
      credit_2: credit_2 ? CGI.unescapeHTML(credit_2) : nil,
      patron_code: address.customer_tag,
      flags: print_flags,
      performance_date: performance.performance_date,
      performance_time: performance.performance_time,
      amount: visible_amount,
      remote_id: id,
      batch_id: batch_id,
      batch_sequence: batch_sequence,
      line_items_attributes: [],
      payments_attributes: [],
      tickets_attributes: []
    }

    # Add line items
    unique_line_items.select { |li| !li.special_offer_id.nil? || li.ticket_count > 0 }.each do |oli|
      line_item_amount = oli.receipt_total
      if oli.is_a?(TicketLineItem) && oli.ticket_class&.hide_pricing
        line_item_amount = 0
      end

      order_payload[:line_items_attributes] << {
        description: oli.receipt_description,
        amount: line_item_amount
      }
    end

    # Add payments
    payments.each do |pay|
      next if pay.receipt_description.blank?

      order_payload[:payments_attributes] << {
        description: pay.receipt_description,
        amount: pay.customer_visible_amount
      }
    end

    # Add tickets with current seat assignments. Per-seat TLIs resolve their
    # seat through seat_assignment_id; legacy aggregated TLIs (nil FK, class
    # holds seats) pool-match by ticket_class_id, mirroring
    # flatten_ticket_line_items. Non-seat tickets (holds_seats=false) print
    # with a blank seat, the same as general admission. Only in-person
    # admission classes (TicketAdmission#prints_ticket?) print; virtual (streaming) and other classes print no
    # ticket but stay on the receipt line items/amount.
    seat_pool = performance.production.has_reserved_seating? ? seats.to_a : []
    # Tickets go out in seat order (see tickets_in_seat_order): tktprint prints
    # them in the order received.
    tickets = []
    ticket_line_items.select { |tli| tli.ticket_class&.prints_ticket? }.each do |tli|
      tli.ticket_count.times do
        seat = nil
        if tli.ticket_class&.holds_seats?
          sa = if tli.seat_assignment_id.present?
                 seat_pool.find { |s| s.id == tli.seat_assignment_id }
               else
                 seat_pool.find { |s| s.ticket_class_id == tli.ticket_class_id }
               end
          if sa
            seat_pool.delete(sa)
            seat = sa.seat
          end
        end

        tickets << [tli.ticket_class.class_code, seat]
      end
    end
    order_payload[:tickets_attributes] = tickets_in_seat_order(tickets).map do |class_code, ticket_seat|
      { ticket_class: class_code, seat: ticket_seat ? ticket_seat.location : "" }
    end

    PrinterTextSanitizer.sanitize_payload(order_payload)
  end

  # Sorts [class_code, seat] pairs by row, then by seat number as a number (2
  # before 10), whatever the ticket class. Shorter row names come first, so row
  # AA follows Z and row 10 follows 9. Tickets without a seat (general
  # admission, add-ons) go last, in the order given.
  def tickets_in_seat_order(tickets)
    seated, unseated = tickets.partition { |_class_code, seat| seat }
    seated.sort_by { |_class_code, seat| [seat.row.length, seat.row.upcase, seat.seat_number] } + unseated
  end

  def reprint_existing_order(batch_id, batch_sequence, client)
    # Send full updated order payload with the reprint request
    payload = build_tktprint_payload(batch_id, batch_sequence)

    Rails.logger.info("TktPrint: Reprinting existing order #{id} (tktprint ID: #{print_order_id})")

    response = client.put("orders/#{print_order_id}/reprint", payload)

    if response.success?
      Rails.logger.info("Successfully marked order #{id} for reprint in tktprint")
      print_order_id # Return the existing print_order_id
    else
      error_msg = "Failed to reprint order #{id} in tktprint: #{response.code} #{response.body}"
      Rails.logger.error(error_msg)
      raise error_msg
    end
  rescue StandardError => e
    Rails.logger.error("Error reprinting order #{id} in tktprint API: #{e.message}")
    raise e
  end

  def send_order_to_tktprint_api(payload, client)
    Rails.logger.debug { "TktPrint: Sending POST /orders.json to #{client.printer.label}" }

    response = client.post('orders', payload)

    if response.success?
      Rails.logger.info("Successfully sent order #{id} to tktprint API")
      parse_tktprint_order_id(response.body)
    else
      error_msg = "Failed to send order #{id} to tktprint: #{response.code} #{response.body}"
      Rails.logger.error(error_msg)
      raise error_msg
    end
  rescue StandardError => e
    Rails.logger.error("Error sending order #{id} to tktprint API: #{e.message}")
    raise e
  end

  def parse_tktprint_order_id(body)
    tktprint_order_id = JSON.parse(body)['id']
    Rails.logger.info("Tktprint order ID: #{tktprint_order_id}")
    tktprint_order_id
  rescue JSON::ParserError => e
    Rails.logger.warn("Failed to parse tktprint response: #{e.message}")
    nil
  end
end

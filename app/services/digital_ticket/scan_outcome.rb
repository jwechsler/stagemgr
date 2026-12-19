# frozen_string_literal: true

module DigitalTicket
  # What one scan came to, and the scanner API payload for it: the result,
  # the usher's message, and enough about the order to check the patron at
  # the door. +order+ is nil when the code matched no ticket.
  class ScanOutcome
    MESSAGES = {
      TicketScan::ADMITTED => 'Admitted',
      TicketScan::ALREADY_ADMITTED => 'Already admitted',
      TicketScan::WRONG_PERFORMANCE => 'Ticket is for another performance',
      TicketScan::SEE_BOX_OFFICE => 'Send to box office',
      TicketScan::NOT_VALID => 'Not a valid ticket'
    }.freeze
    # wrong_performance's message when the scanning device's venue is not the
    # ticket's.
    ANOTHER_VENUE_MESSAGE = 'Ticket is for another venue'

    attr_reader :result, :order, :ticket_scan

    def self.from_scan(ticket_scan)
      new(result: ticket_scan.result, order: ticket_scan.order, ticket_scan: ticket_scan)
    end

    def initialize(result:, order:, ticket_scan:)
      @result = result
      @order = order
      @ticket_scan = ticket_scan
      freeze
    end

    # A wrong-performance answer names the ticket's own performance, so the
    # usher can tell the patron which day and time it is for. When the
    # scanning device is assigned to a venue and the ticket is for a
    # different one, it names that venue too.
    def message
      text = MESSAGES.fetch(result)
      performance = order&.performance
      return text unless result == TicketScan::WRONG_PERFORMANCE && performance

      venue = other_venue(performance)
      return "#{ANOTHER_VENUE_MESSAGE}: #{venue.name}, #{performance_when(performance)}" if venue

      "#{text}: #{performance_when(performance)}"
    end

    def to_h
      payload = { result: result, message: message, order_id: order&.id }
      return payload if order.nil?

      payload.merge!(order_details)
      payload.merge!(first_admission) if result == TicketScan::ALREADY_ADMITTED
      payload
    end

    def as_json(*)
      to_h.as_json
    end

    private

    def performance_when(performance)
      "#{performance.performance_date.to_formatted_s(:numeric_date)} " \
        "at #{performance.performance_at.to_formatted_s(:hour_min).strip}"
    end

    # The ticket's venue when the scanning device is assigned a different
    # one, otherwise nil.
    def other_venue(performance)
      device_venue_id = ticket_scan&.scanner_device&.venue_id
      venue = performance.production&.venue
      return nil if device_venue_id.nil? || venue.nil? || venue.id == device_venue_id

      venue
    end

    def order_details
      performance = order.performance
      performance_at = performance&.performance_at
      { holder_name: order.door_holder_name }
        .merge(order.door_seating)
        .merge(production: performance&.production&.name,
               performance_at: performance_at&.in_time_zone&.iso8601)
    end

    # When and how the order was first admitted. fulfilled_at is nil on
    # orders fulfilled before it was recorded.
    def first_admission
      digital = order.fulfilled_via == DigitalTicketable::FULFILLED_VIA_DIGITAL
      { first_admitted_at: order.fulfilled_at&.in_time_zone&.iso8601,
        first_admitted_via: order.fulfilled_via,
        first_admitted_by: (admitting_device_name if digital) }
    end

    def admitting_device_name
      order.ticket_scans.admitted.order(:scanned_at, :id).first&.scanner_device&.name
    end
  end
end

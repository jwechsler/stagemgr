# frozen_string_literal: true

module DigitalTicket
  # One scan of a digital ticket by an usher's phone, live or uploaded from
  # its offline queue. Decides the outcome under a row lock on the order, so
  # two phones scanning one code get exactly one admitted; admits the order
  # (Fulfilled, stamped digital, without printing); and logs every attempt as
  # a TicketScan. A retried upload (same device and client_scan_id) returns
  # the stored outcome and leaves the order alone.
  class Scan
    # A ticket admits only within this long of its performance's curtain,
    # before or after, judged by when it was scanned (the phone's clock for
    # an offline scan): a matinee ticket does not admit at the evening show.
    # The door list publishes it so the phone applies the same rule offline.
    ADMISSION_WINDOW = 90.minutes

    def self.call(device:, code:, scanned_at: Time.current, offline: false, client_scan_id: nil)
      new(device: device, code: code, scanned_at: scanned_at, offline: offline,
          client_scan_id: client_scan_id).call
    end

    def initialize(device:, code:, scanned_at:, offline:, client_scan_id:)
      @device = device
      @code = code
      @offline = offline ? true : false
      @client_scan_id = client_scan_id.presence
      @scanned_at = clamp((scanned_at || Time.current).in_time_zone)
    end

    def call
      previous = previous_scan
      return ScanOutcome.from_scan(previous) if previous

      outcome = scan
      @device.seen!
      outcome
    rescue ActiveRecord::RecordNotUnique
      # Another request logged this client_scan_id first; its outcome stands
      # and this one's order changes were rolled back with the insert.
      previous = previous_scan
      raise unless previous

      ScanOutcome.from_scan(previous)
    end

    private

    # A phone's clock may run ahead; nothing is admitted in the future.
    def clamp(time)
      return time unless @offline

      [time, Time.current].min
    end

    def previous_scan
      return nil if @client_scan_id.nil?

      @device.ticket_scans.find_by(client_scan_id: @client_scan_id)
    end

    def scan
      order = find_order
      return log(TicketScan::NOT_VALID, nil) if order.nil?

      order.with_lock(requires_new: true) do
        log(decide(order), order)
      end
    end

    def find_order
      token = DigitalTicket.token_from(@code)
      token && TicketOrder.find_by(ticket_token: token)
    end

    # A valid ticket for a venue this device does not admit is answered
    # wrong_performance before anything else, so the usher at the wrong door
    # sends the patron to the right venue rather than to the box office.
    def decide(order)
      status = order.door_status
      return TicketScan::NOT_VALID if status == :not_valid
      return TicketScan::WRONG_PERFORMANCE unless @device.admits_venue?(order.performance&.production&.venue)

      case status
      when :see_box_office then TicketScan::SEE_BOX_OFFICE
      when :used
        keep_earliest_scan_time(order)
        TicketScan::ALREADY_ADMITTED
      else admit_if_in_window(order)
      end
    end

    def admit_if_in_window(order)
      return TicketScan::WRONG_PERFORMANCE unless within_admission_window?(order.performance)

      order.status = Order::FULFILLED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_DIGITAL, at: @scanned_at)
      order.save!
      TicketScan::ADMITTED
    rescue ActiveRecord::RecordInvalid => e
      # The order fails a check the box office can resolve (seats no longer
      # matching tickets, a removed allocation): the patron goes there.
      Rails.logger.error("Scan could not admit order #{order.id}: #{e.record.errors.full_messages.join('; ')}")
      order.restore_attributes
      TicketScan::SEE_BOX_OFFICE
    end

    # Both are zoned instants (performance_at is parsed in Time.zone), so the
    # difference is true elapsed time. DigitalTicket.pretend_time (development
    # only) stands in for the scan time here and nowhere else: fulfilled_at
    # and the scan log keep the real time.
    def within_admission_window?(performance)
      judged_at = DigitalTicket.pretend_time || @scanned_at
      (judged_at - performance.performance_at).abs <= ADMISSION_WINDOW
    end

    # An offline scan uploaded after another phone admitted the order online:
    # the earliest scan is the fulfillment time.
    def keep_earliest_scan_time(order)
      return unless @offline && order.fulfilled_via == DigitalTicketable::FULFILLED_VIA_DIGITAL
      return unless order.fulfilled_at.present? && @scanned_at < order.fulfilled_at

      order.update_column(:fulfilled_at, @scanned_at)
    end

    def log(result, order)
      ticket_scan = TicketScan.create!(scanner_device: @device, order_id: order&.id, result: result,
                                       scanned_at: @scanned_at, offline: @offline,
                                       client_scan_id: @client_scan_id)
      ScanOutcome.new(result: result, order: order, ticket_scan: ticket_scan)
    end
  end
end

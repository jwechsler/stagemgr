# frozen_string_literal: true

module DigitalTicket
  # The day's digital tickets for the scanner app to keep on the phone, so it
  # can answer at the door while offline. Each ticket is listed by the SHA-256
  # digest of its token: the phone digests what it scans and compares, so the
  # list never holds a usable ticket code.
  class DoorList
    # With a +venue+ (the scanning device's), only that venue's performances
    # and their tickets are listed; without one, every venue's.
    def self.for(date = DigitalTicket.door_list_date, venue: nil)
      new(date, venue: venue).to_h
    end

    def initialize(date, venue: nil)
      @date = date
      @venue = venue
    end

    # pretend_time appears only when DigitalTicket.pretend_time (a development
    # setting) is set, so the app judges offline scans by it and can warn;
    # venue only when the list is for one venue.
    def to_h
      {
        generated_at: Time.current.iso8601,
        date: @date.iso8601,
        venue: @venue&.name,
        admission_window_seconds: Scan::ADMISSION_WINDOW.to_i,
        pretend_time: DigitalTicket.pretend_time&.iso8601,
        performances: performances.map { |performance| performance_entry(performance) },
        tickets: orders.map { |order| ticket_entry(order) }
      }.compact
    end

    private

    def performances
      @performances ||= performance_scope.includes(production: %i[venue seat_map]).to_a
    end

    def performance_scope
      scope = Performance.where(performance_date: @date, status: Performance::ACTIVE)
      return scope if @venue.nil?

      scope.joins(:production).where(productions: { venue_id: @venue.id })
    end

    # Everything door_seating, door_status and door_holder_name read, loaded
    # up front; each order's performance comes from the list above.
    def orders
      @orders ||= TicketOrder.where(performance_id: performances.map(&:id)).where.not(ticket_token: nil)
                             .includes(:address, seats: :seat, ticket_line_items: :ticket_class)
                             .order(:id).to_a.tap do |records|
        ActiveRecord::Associations::Preloader.new(records: records, associations: :performance,
                                                  available_records: performances).call
      end
    end

    def performance_entry(performance)
      listed = orders.select { |order| order.performance_id == performance.id }
      {
        id: performance.id,
        production: performance.production.name,
        performance_at: performance.performance_at.iso8601,
        venue: performance.production.venue&.name,
        counts: {
          digital_orders: listed.count(&:digital_ticket?),
          admitted: listed.count { |order| admitted_digitally?(order) }
        }
      }
    end

    def admitted_digitally?(order)
      order.fulfilled? && order.fulfilled_via == DigitalTicketable::FULFILLED_VIA_DIGITAL
    end

    def ticket_entry(order)
      {
        token_digest: Digest::SHA256.hexdigest(order.ticket_token),
        order_id: order.id,
        performance_id: order.performance_id,
        performance_at: order.performance.performance_at.iso8601,
        holder_name: order.door_holder_name
      }.merge(order.door_seating).merge(status: order.door_status.to_s)
    end
  end
end

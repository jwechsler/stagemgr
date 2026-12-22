class HouseManagementReport < Report
  STAFF_MARKDOWN = Redcarpet::Markdown.new(
    Redcarpet::Render::HTML.new(escape_html: true, safe_links_only: true), autolink: true
  )
  attr_accessor :for_date

  def initialize(for_date, reporting_user_id = nil)
    super(reporting_user_id)
    self.for_date = for_date
  end

  def self.ticket_orders(for_date)
    TicketOrder.includes(:address, { performance: :production }, { seats: :seat }).where(
      'performances.performance_date = :performance_date and orders.status in (:attending)',
      { performance_date: for_date, attending: (Order::FINALIZED_STATUSES + Order::HELD_STATUSES) }
    )
               .order('productions.venue_id, performances.performance_time, addresses.last_name, addresses.first_name')
  end

  def ticket_orders
    HouseManagementReport.ticket_orders(for_date)
  end

  def house_tags(address)
    if address.nil?
      []
    else
      address.address_tags.select do |tag|
        next false if AddressTag::HOUSE_REPORT_IGNORED_LABELS.include?(tag.tag_label)

        tag.theater_id.blank? || tag.theater.producing?
      end
    end
  end

  def visits_by_address(address_ids)
    return {} if address_ids.empty?

    scope = TicketOrder.attending.joins(:performance)
                       .where(address_id: address_ids)
                       .where('performances.performance_date <= ?', for_date)
    range_days = Rails.configuration.x.server_config['report_frequent_customer_range_days']
    scope = scope.where('performances.performance_date >= ?', for_date - range_days.to_i) if range_days
    scope.group(:address_id).count
  end

  def frequent_customer_threshold
    Rails.configuration.x.server_config['report_frequent_customer_at']
  end

  # Order-level request plus per-seat wheelchair requests, one per line. The
  # result is HTML-safe: the <br/> is ours, everything typed is escaped.
  # A member's preferred seating is the fallback only when there are neither.
  def special_requests_for(order, seat_requests)
    lines = [order.special_request.presence, *seat_requests].compact
    return lines.map { |line| escape_typed(line) }.join('<br/>').html_safe if lines.any? # rubocop:disable Rails/OutputSafety

    order.address.is_current_member? ? escape_typed(order.address.current_membership.preferred_seating) : ''
  end

  def create
    orders = ticket_orders
    report = []
    headers = %i[production_name performance_code patron_name seats special_requests notes is_member
                 is_donor visits photo]
    visit_counts = visits_by_address(orders.map(&:address_id).uniq)
    threshold = frequent_customer_threshold
    orders.each do |o|
      seat_assignments = o.seat_assignments
      seat_requests = o.seat_wheelchair_requests
      print_tags = house_tags(o.address)
      visit_count = visit_counts[o.address_id] || 0
      frequent_attendee = threshold && visit_count >= threshold.to_i
      unless o.special_request.present? || seat_requests.any? || o.notes.present? || o.address.is_current_member? || o.address.is_donor? || !print_tags.empty? || o.assigned_seats? || o.address.photo.attached? || o.address.vip? || frequent_attendee
        next
      end

      note_column = o.address.vip? ? 'VIP' : ''
      if o.notes.present?
        note_column += '<br/>' if note_column.present?
        note_column += staff_markdown(o.notes)
      end
      unless print_tags.empty?
        note_column += '<br/>' if note_column.present?
        note_column += 'Patron Notes: ' + print_tags.map { |tag|
          r = "<i><font size=\"-1\" >#{escape_typed(tag.tag_label)}"
          r += " [#{escape_typed(tag.theater.name)}]" unless tag.theater_id.nil? || tag.theater.producing?
          r += " (#{escape_typed(tag.tag_value)})" if tag.tag_value.present?
          r += '</font></i>'
          r
        }.join(', ')
      end
      if seat_assignments.present?
        note_column += '<br/>' if note_column.present?
        note_column += "Seating: <i><font size=\"-1\" >#{escape_typed(seat_assignments)}</font></i>"
      end

      report << {
        production_name: o.performance.production.name,
        patron_name: o.address.full_name,
        performance_code: o.performance.performance_code,
        special_requests: special_requests_for(o, seat_requests),
        notes: note_column.html_safe, # rubocop:disable Rails/OutputSafety -- typed parts are escaped above
        is_member: o.address.is_current_member?,
        is_donor: o.address.is_donor? ? o.address.most_recent_donation_tier : '',
        seats: o.number_of_seats,
        visits: visit_count,
        photo: o.address.photo
      }
    end

    [headers, report]
  end

  private

  # Order notes are written by staff (no public form or parameter list accepts
  # them), so their markdown renders: bold, lists, links. Raw HTML is still
  # escaped and only http(s)/mailto links become links.
  def staff_markdown(text)
    STAFF_MARKDOWN.render(text.to_s).html_safe # rubocop:disable Rails/OutputSafety
  end

  # Typed text as inert HTML. Blank lines still separate paragraphs; no other
  # markup or markdown (a javascript: link, say) takes effect.
  def escape_typed(text)
    ERB::Util.html_escape(text).to_str.gsub(/(?:\r?\n[ \t]*){2,}/, '<br/><br/>').html_safe # rubocop:disable Rails/OutputSafety
  end
end

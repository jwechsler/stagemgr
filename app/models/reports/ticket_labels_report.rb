# The Print Tickets report's list of attendees for one ticket printer and one
# day: one row per order, in will-call order (performance, then the surname
# the order is held under). The list is every reservation for the day,
# fulfilled or not, paper or digital (list_order_ids), with columns saying
# which; building it never changes an order. Staff working from it mark
# orders fulfilled by hand on the order page. order_ids picks the narrower
# set the Print button sends to the printer. The queued TicketLabelsExport
# builds the rows for exactly the ids it is given.
class TicketLabelsReport < Report
  HEADERS = %i[reserved_under performance_code tickets order_id profile member_id first_time
               last_24_months donor fulfilled digital_ticket].freeze
  ATTENDANCE_WINDOW = 2.years
  LIST_STATUSES = [Order::PROCESSED, Order::FULFILLED].freeze

  # Ids of the PROCESSED paper-ticket orders, with tickets, for active
  # performances on through_date at venues that route to printer
  # (TicketPrinters.venues_for), in will-call order: what Print prints.
  def self.order_ids(through_date, printer)
    sorted_ids(candidate_orders(through_date, printer).where(status: Order::PROCESSED, digital_ticket: false))
  end

  # Ids of every reservation for the same day and venues, PROCESSED or
  # FULFILLED, paper or digital, in will-call order: the list Download queues.
  def self.list_order_ids(through_date, printer)
    sorted_ids(candidate_orders(through_date, printer).where(status: LIST_STATUSES))
  end

  def self.sorted_ids(orders)
    orders = orders.to_a.sort_by { |o| [o.performance.performance_code, sort_surname(o)] }
    orders.select(&:contains_tickets?).map(&:id)
  end
  private_class_method :sorted_ids

  # Orders for active performances on through_date at printer's venues, any
  # status; callers narrow the status.
  def self.candidate_orders(through_date, printer)
    TicketOrder.joins(:performance).joins(performance: :production).joins(:address)
               .includes(:ticket_line_items, :performance, :address)
               .where(performances: { status: 'Active' })
               .where('performances.performance_date <= ? and performances.performance_date > ?',
                      through_date, through_date - 1.day)
               .where(productions: { status: Production.visible_statuses,
                                     venue_id: TicketPrinters.venues_for(printer).select(:id) })
               .order('performances.performance_date, productions.production_code, ' \
                      'performances.performance_code, addresses.last_name')
  end
  private_class_method :candidate_orders

  def self.sort_surname(order)
    surname = order.hold_under.blank? ? order.address.last_name : Address.parse_name(order.hold_under).last
    surname.to_s.downcase
  end
  private_class_method :sort_surname

  def initialize(order_ids, reporting_user_id = nil)
    super(HEADERS, reporting_user_id)
    @order_ids = Array(order_ids).map(&:to_i)
    @data = []
  end

  # @return the FileStore holding ticket_labels-<user id>.csv when there is a
  #   reporting user, else [headers, rows]
  def create
    orders_by_id = TicketOrder.where(id: @order_ids)
                              .includes(:ticket_line_items, :address, :performance)
                              .index_by(&:id)
    @order_ids.each do |id|
      order = orders_by_id[id]
      data << label_row(order) unless order.nil?
    end
    report_data(report_filename("ticket_labels-#{reporting_user_id}.csv"))
  end

  private

  def label_row(order)
    address = order.address
    member_id = member_codes(order)
    is_donor = address.is_donor?
    is_first_time = address.first_time_paying?(order)
    { reserved_under: ticket_name(order),
      performance_code: order.performance.performance_code,
      tickets: order.ticket_detail_description,
      profile: attendance_code(member_id, is_first_time, is_donor),
      order_id: order.id,
      member_id: member_id,
      first_time: is_first_time,
      last_24_months: address.performances_attended(ATTENDANCE_WINDOW.ago).count,
      donor: is_donor,
      fulfilled: order.status == Order::FULFILLED,
      digital_ticket: order.digital_ticket? }
  end

  # Member codes of the memberships that paid for the order, comma-joined
  # with a trailing space, or '' for none.
  def member_codes(order)
    return '' if order.membership_payments.empty?

    "#{order.membership_payments.to_a.map { |mp| mp.membership.member_code }.join(',')} "
  end

  # Member codes, then N (new) or R (returning), then A for a donor.
  def attendance_code(member_id, is_first_time, is_donor)
    code = member_id + (is_first_time ? 'N' : 'R')
    code += 'A' if is_donor
    code
  end

  # "Last, F" for the name the order is held under, else the buyer's name.
  def ticket_name(order)
    if order.hold_under.blank?
      label_name(order.address.last_name, order.address.first_name)
    else
      # parse_name returns [full_name, first, middle, last].
      _, first_name, _, last_name = Address.parse_name(order.hold_under)
      label_name(last_name, first_name)
    end
  end

  def label_name(last_name, first_name)
    separator = last_name.blank? || first_name.blank? ? '' : ', '
    last_name.to_s + separator + (first_name.blank? ? '' : first_name.first)
  end
end

# The Print Tickets report's list of attendees for one ticket printer and one
# day: one row per order, in will-call order (performance, then the surname
# the order is held under). The list is every reservation for the day,
# fulfilled or not, paper or digital (list_order_ids), with columns saying
# which; building it never changes an order. Staff working from it mark
# orders fulfilled by hand on the order page. order_ids picks the narrower
# set the Print button sends to the printer. The queued TicketReservationsExport
# builds the rows for exactly the ids it is given.
class TicketReservationsReport < Report
  HEADERS = %i[reserved_under performance_code tickets seats order_id member_id first_time
               donor fulfilled digital_ticket].freeze
  # The CSV's header row, one per HEADERS key; the rows stay keyed by HEADERS.
  HEADER_LABELS = {
    reserved_under: 'Reserved Under', performance_code: 'Performance Code', tickets: 'Tickets',
    seats: 'Seats', order_id: 'Order ID', member_id: 'Member ID', first_time: 'First Time',
    donor: 'Donor', fulfilled: 'Fulfilled', digital_ticket: 'Digital Ticket'
  }.freeze
  # A yes in the yes-or-no columns; a no is left blank.
  CHECK_MARK = "\u2713".freeze
  UTF8_BOM = "\uFEFF".freeze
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

  # @return the FileStore holding ticket_reservations-<user id>.csv when there is a
  #   reporting user, else [headers, rows]
  def create
    orders_by_id = TicketOrder.where(id: @order_ids)
                              .includes(:ticket_line_items, :address, :performance, seats: :seat)
                              .index_by(&:id)
    @order_ids.each do |id|
      order = orders_by_id[id]
      data << reservation_row(order) unless order.nil?
    end
    report_data(report_filename("ticket_reservations-#{reporting_user_id}.csv"))
  end

  def header_labels
    headers.map { |header| HEADER_LABELS.fetch(header) }
  end

  # Leads the file with a UTF-8 byte order mark so spreadsheet programs
  # (Excel in particular) read the check marks as UTF-8.
  def write_file_data(file_path, filestore, data)
    super(file_path, filestore, "#{UTF8_BOM}#{data}")
  end

  private

  def reservation_row(order)
    address = order.address
    member_id = member_codes(order)
    is_donor = address.is_donor?
    is_first_time = address.first_time_paying?(order)
    { reserved_under: ticket_name(order),
      performance_code: order.performance.performance_code,
      tickets: order.ticket_detail_description,
      seats: OrderDecorator.new(order).seats.to_s,
      order_id: order.id,
      member_id: member_id,
      first_time: check_mark(is_first_time),
      donor: check_mark(is_donor),
      fulfilled: check_mark(order.status == Order::FULFILLED),
      digital_ticket: check_mark(order.digital_ticket?) }
  end

  def check_mark(flag)
    flag ? CHECK_MARK : ''
  end

  # Member codes of the memberships that paid for the order, comma-joined,
  # or '' for none.
  def member_codes(order)
    order.membership_payments.to_a.map { |mp| mp.membership.member_code }.join(',')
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

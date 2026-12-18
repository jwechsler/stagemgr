# The one reader of Rails.configuration.x.tktprint (config/ticket_print.yml for
# the current environment). The config is read on every call, never cached, so
# specs can stub or reassign it.
#
#   service: "http://user:pass@host:3000"      # the default printer
#   printers:                                  # optional, named printers
#     main_box_office: { label: "Main Box Office" }                  # uses the default service
#     second_counter:  { label: "Second Counter", service: "https://..." }
#
# Malformed content is ignored with a logged warning rather than raised: a bad
# printers: block must not stop orders from processing, and everything it
# would have named falls back to the default printer. A non-hash config, a
# non-hash printers: block, and a printer entry that is not a hash are each
# skipped this way.
#
# One more printer exists in every environment whatever the file says: the
# CSV list (handle csv_list). A venue is set to it deliberately in Admin, and
# then nothing ever prints for that venue: staff work from the Print Tickets
# list, and fulfilling one of its orders marks it fulfilled without printing.
# It is not part of `all`, and a file entry under that handle is ignored.
module TicketPrinters
  DEFAULT_LABEL = 'Default printer'.freeze
  CSV_LIST_HANDLE = 'csv_list'.freeze
  CSV_LIST_LABEL = 'CSV list (no printing)'.freeze

  Printer = Data.define(:handle, :label, :service) do
    def configured?
      service.present?
    end

    def csv_list?
      handle == CSV_LIST_HANDLE
    end

    # The service URL carries the tktprint password, so it is never printed.
    def inspect
      "#<TicketPrinters::Printer handle=#{handle.inspect} label=#{label.inspect} configured=#{configured?}>"
    end
    alias_method :to_s, :inspect

    # IRB and pp print through pretty_print, which Data defines apart from
    # inspect.
    def pretty_print(printer)
      printer.text(inspect)
    end
  end

  module_function

  def default
    Printer.new(handle: nil, label: DEFAULT_LABEL, service: config['service'].presence)
  end

  # The printer for venues that never print; see the header comment.
  def csv_list
    Printer.new(handle: CSV_LIST_HANDLE, label: CSV_LIST_LABEL, service: nil)
  end

  # Named printers only, in file order. Never the CSV list.
  def all
    default_service = default.service
    printer_entries.map { |handle, entry| build_printer(handle, entry, default_service) }
  end

  # The named printer for handle (the CSV list for its handle); the default
  # printer when handle is blank or not defined in this environment (logged,
  # since it usually means a handle stored in the database that this
  # environment's file does not name).
  def find(handle)
    return default if handle.blank?

    printer = named(handle)
    return printer if printer

    Rails.logger.warn("TicketPrinters: no printer '#{handle}' in config/ticket_print.yml; using the default printer")
    default
  end

  # The named printer for handle (the CSV list for its handle), or nil when
  # this environment does not define it. No fallback: for callers that must
  # know the handle really resolved.
  def named(handle)
    return csv_list if handle.to_s == CSV_LIST_HANDLE

    all.find { |p| p.handle == handle.to_s }
  end

  # The printer of the venue where the order's show plays: its performance's
  # production's venue. Any missing link along the way gives the default
  # printer.
  def for(order)
    venue = %i[performance production venue].reduce(order) { |record, link| record&.public_send(link) }
    find(venue&.ticket_printer)
  end

  # The venues whose tickets print on printer (a Printer from `all`,
  # `default` or `csv_list`), as a Venue relation. A named printer, and the
  # CSV list, has the venues storing its handle. The default printer has the
  # venues with no handle and those whose handle this environment does not
  # define, since `find` sends those to the default printer too.
  def venues_for(printer)
    return Venue.where(ticket_printer: printer.handle) if printer.handle.present?

    resolved_handles = all.map(&:handle) << CSV_LIST_HANDLE
    Venue.where(ticket_printer: nil).or(Venue.where.not(ticket_printer: resolved_handles))
  end

  def configured?
    default.configured? || all.any?(&:configured?)
  end

  # What is malformed in the file's shape, one message each; empty when it is
  # well formed. setup:doctor reports these; `all` logs them.
  def config_problems
    raw = Rails.configuration.x.tktprint
    return [] if raw.nil?
    return ["ticket_print config is a #{raw.class}, not a hash"] unless raw.is_a?(Hash)

    printers = raw['printers']
    return [] if printers.nil?
    return ["'printers' in config/ticket_print.yml is not a hash"] unless printers.is_a?(Hash)

    printers.reject { |_handle, entry| entry.is_a?(Hash) }.keys.map do |handle|
      "printer '#{handle}' in config/ticket_print.yml is not a hash"
    end + reserved_handle_problems(printers)
  end

  def config
    raw = Rails.configuration.x.tktprint
    raw.is_a?(Hash) ? raw : {}
  end

  # The well-formed entries under printers:. Anything malformed is skipped
  # and logged (see config_problems).
  def printer_entries
    config_problems.each { |problem| Rails.logger.warn("TicketPrinters: #{problem}; ignoring it") }
    printers = config['printers']
    return [] unless printers.is_a?(Hash)

    printers.select { |handle, entry| entry.is_a?(Hash) && handle.to_s != CSV_LIST_HANDLE }
  end

  def reserved_handle_problems(printers)
    return [] unless printers.key?(CSV_LIST_HANDLE)

    ["printer '#{CSV_LIST_HANDLE}' in config/ticket_print.yml is a reserved name " \
     '(set a venue to CSV list in Admin instead)']
  end

  def build_printer(handle, entry, default_service)
    Printer.new(
      handle: handle.to_s,
      label: entry['label'].presence || handle.to_s.humanize,
      service: entry['service'].presence || default_service
    )
  end

  private_class_method :config, :printer_entries, :reserved_handle_problems, :build_printer
end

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
module TicketPrinters
  DEFAULT_LABEL = 'Default printer'.freeze

  Printer = Data.define(:handle, :label, :service) do
    def configured?
      service.present?
    end

    # The service URL carries the tktprint password, so it is never printed.
    def inspect
      "#<TicketPrinters::Printer handle=#{handle.inspect} label=#{label.inspect} configured=#{configured?}>"
    end
    alias_method :to_s, :inspect
  end

  module_function

  def default
    Printer.new(handle: nil, label: DEFAULT_LABEL, service: config['service'].presence)
  end

  # Named printers only, in file order.
  def all
    default_service = default.service
    printer_entries.map { |handle, entry| build_printer(handle, entry, default_service) }
  end

  # The named printer for handle; the default printer when handle is blank or
  # not defined in this environment (logged, since it usually means a handle
  # stored in the database that this environment's file does not name).
  def find(handle)
    return default if handle.blank?

    printer = named(handle)
    return printer if printer

    Rails.logger.warn("TicketPrinters: no printer '#{handle}' in config/ticket_print.yml; using the default printer")
    default
  end

  # The named printer for handle, or nil when this environment does not define
  # it. No fallback: for callers that must know the handle really resolved.
  def named(handle)
    all.find { |p| p.handle == handle.to_s }
  end

  # The printer at the building where the order's show plays: its
  # performance's production's venue's location. Any missing link along the
  # way gives the default printer.
  def for(order)
    location = %i[performance production venue location].reduce(order) { |record, link| record&.public_send(link) }
    find(location&.ticket_printer)
  end

  def configured?
    default.configured? || all.any?(&:configured?)
  end

  def config
    raw = Rails.configuration.x.tktprint
    return {} if raw.nil?
    return raw if raw.is_a?(Hash)

    Rails.logger.warn("TicketPrinters: ticket_print config is a #{raw.class}, not a hash; ignoring it")
    {}
  end

  def printer_entries
    printers = config['printers']
    return [] if printers.nil?

    unless printers.is_a?(Hash)
      Rails.logger.warn("TicketPrinters: 'printers' in config/ticket_print.yml is not a hash; ignoring it")
      return []
    end

    printers.select do |handle, entry|
      next true if entry.is_a?(Hash)

      Rails.logger.warn("TicketPrinters: printer '#{handle}' in config/ticket_print.yml is not a hash; ignoring it")
      false
    end
  end

  def build_printer(handle, entry, default_service)
    Printer.new(
      handle: handle.to_s,
      label: entry['label'].presence || handle.to_s.humanize,
      service: entry['service'].presence || default_service
    )
  end

  private_class_method :config, :printer_entries, :build_printer
end

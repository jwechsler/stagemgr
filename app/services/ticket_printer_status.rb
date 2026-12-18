# Whether each ticket printer's tktprint service answers, for the notice on
# the Reports page before staff click Print. It checks the computer running
# the print service, not the printer itself (paper, jams).
#
# The probe is a GET of a print batch that does not exist: tktprint answers
# 404 when it is up and accepts the password, 401 when it rejects the
# password, and creates nothing either way.
#
# Printers sharing one service URL (named printers inherit the default's) are
# probed once, and distinct services are probed in parallel threads, so a
# check takes about one TIMEOUT however many printers there are. The service
# URL carries the tktprint password, so it is never logged or returned.
class TicketPrinterStatus
  TIMEOUT = 2 # seconds
  PROBE_PATH = 'print_batches/stagemgr-reachability-check'.freeze
  UNAUTHORIZED_CODES = [401, 403].freeze

  Result = Data.define(:printer, :state) do
    def message
      case state
      when :unreachable
        "#{printer.label} is not responding. Use Download to get the ticket list."
      when :unauthorized
        "#{printer.label} rejected Stagemgr's password. Check its service in config/ticket_print.yml. " \
        'Use Download to get the ticket list.'
      end
    end
  end

  # One Result per printer that has a print service, in the order given; the
  # CSV list and printers with no service are skipped.
  def self.check(printers)
    configured = printers.select(&:configured?)
    states = probe_services(configured.uniq(&:service))
    configured.map { |printer| Result.new(printer: printer, state: states.fetch(printer.service)) }
  end

  # { service => state } for one representative printer per service. Clients
  # are built here, in the calling thread, so the probe threads only make
  # the request and load no code.
  def self.probe_services(printers)
    clients = printers.map { |printer| TicketPrintClient.new(printer, timeout: TIMEOUT) }
    threads = clients.map do |client|
      Thread.new do
        Thread.current.report_on_exception = false # state_of logs it, without the message
        client.get(PROBE_PATH)
      end
    end
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
      clients.zip(threads).to_h { |client, thread| [client.printer.service, state_of(thread)] }
    end
  end

  def self.state_of(thread)
    code = thread.value.code
    return :unreachable if code.nil?
    return :unauthorized if UNAUTHORIZED_CODES.include?(code)

    :ok
  rescue StandardError => e
    Rails.logger.error("TicketPrinterStatus: probe raised #{e.class}")
    :unreachable
  end

  private_class_method :probe_services, :state_of
end

# The most recent failed print job per ticket printer, so the Reports page can
# say so: printing runs in a Resque job, long after the button was pressed,
# so the person at the printer otherwise never learns it failed.
#
# Kept in Redis through Resque.redis because the web process and the worker
# must both see it (production's Rails.cache is per process). One key per
# printer handle; the value is only the failure time. Never the exception
# message or the service URL, which can carry the tktprint password.
#
# Every method logs and carries on when Redis fails: recording a failure must
# never break a print job, and reading them must never break the Reports page.
module TicketPrintFailures
  EXPIRES_AFTER = 12.hours
  KEY_PREFIX = 'ticket_print_failures'.freeze
  # The key token for the default printer, whose handle is nil.
  DEFAULT_TOKEN = 'default'.freeze

  Failure = Data.define(:printer, :failed_at)

  module_function

  def record(printer)
    Resque.redis.set(key_for(printer.handle), Time.current.iso8601, ex: EXPIRES_AFTER.to_i)
  rescue Redis::BaseError => e
    log_redis_error('record', e)
  end

  def clear(printer)
    Resque.redis.del(key_for(printer.handle))
  rescue Redis::BaseError => e
    log_redis_error('clear', e)
  end

  # Failures for the printers this environment defines, newest first. A
  # failure recorded for a printer since removed from the file just expires.
  def current
    handles = [nil] + TicketPrinters.all.map(&:handle)
    values = Resque.redis.mget(*handles.map { |handle| key_for(handle) })
    failures = handles.zip(values).filter_map { |handle, value| build_failure(handle, value) }
    failures.sort_by(&:failed_at).reverse
  rescue Redis::BaseError => e
    log_redis_error('read', e)
    []
  end

  def key_for(handle)
    "#{KEY_PREFIX}:#{handle.presence || DEFAULT_TOKEN}"
  end

  def build_failure(handle, value)
    return nil if value.blank?

    Failure.new(printer: TicketPrinters.find(handle), failed_at: Time.zone.iso8601(value))
  rescue ArgumentError
    Rails.logger.warn("TicketPrintFailures: unreadable failure time for #{key_for(handle)}; ignoring it")
    nil
  end

  def log_redis_error(action, error)
    Rails.logger.warn("TicketPrintFailures: could not #{action} print failures (#{error.class}: #{error.message})")
  end

  private_class_method :key_for, :build_failure, :log_redis_error
end

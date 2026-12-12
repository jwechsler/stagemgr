# frozen_string_literal: true

# The public ticket page URL that a digital ticket's QR code carries, and the
# way back from a scanned code to its token. The mailer, the ticket page and
# the scanner API all go through these methods.
module DigitalTicket
  # Name of the QR code's inline attachment in order mail.
  QR_ATTACHMENT = 'digital-ticket.jpg'
  # A ticket token: DigitalTicketable::TICKET_TOKEN_BYTES of urlsafe base64.
  TOKEN_PATTERN = '[A-Za-z0-9_-]{32}'
  BARE_TOKEN = /\A#{TOKEN_PATTERN}\z/
  URL_TOKEN = %r{/t/(#{TOKEN_PATTERN})/?\z}

  # Absolute URL of +order+'s public ticket page, nil before a token is
  # issued. Built from the mailer URL options, which carry the sub-URI as
  # :script_name, so the mount point appears once in a web request and in a
  # Resque worker alike (see lib/mailer_url_options.rb).
  def self.url_for(order)
    return nil if order.ticket_token.blank?

    Rails.application.routes.url_helpers.digital_ticket_url(
      order.ticket_token, **Rails.application.config.action_mailer.default_url_options
    )
  end

  # Absolute base URL of the scanner API (.../api/scanner/v1), from the same
  # mailer URL options as url_for so the sub-URI appears exactly once. The
  # pairing QR carries it so the phone knows which server to talk to.
  def self.scanner_api_url
    Rails.application.routes.url_helpers.api_scanner_v1_pairing_url(
      **Rails.application.config.action_mailer.default_url_options
    ).delete_suffix('/pairing')
  end

  # The moment the scanner API judges scans and builds the door list by, in
  # place of the real clock: `scanner_pretend_time` in config/server.yml (for
  # example "2027-02-17 13:00", read in the app's time zone), so the scanner
  # app can be debugged against existing development orders. A frozen clock:
  # it does not tick. Nil when the key is absent or blank, and nil (with a
  # warning in the log) when it does not parse. In production the key is
  # ignored whatever it says: a mis-copied config must never shift the door's
  # clock.
  def self.pretend_time
    return nil if Rails.env.production?

    raw = Rails.configuration.x.server_config&.[]('scanner_pretend_time')
    return nil if raw.blank?

    parse_pretend_time(raw)
  end

  # The day the door list is for: the pretend time's date when one is set.
  def self.door_list_date
    pretend_time&.to_date || Date.current
  end

  def self.parse_pretend_time(raw)
    # A quoted string parses in Time.zone; YAML may also hand over a Time or Date.
    parsed = raw.in_time_zone if raw.respond_to?(:in_time_zone)
    Rails.logger.warn("Ignoring scanner_pretend_time #{raw.inspect}: not a date and time") if parsed.nil?
    parsed
  rescue ArgumentError, RangeError
    Rails.logger.warn("Ignoring scanner_pretend_time #{raw.inspect}: not a date and time")
    nil
  end
  private_class_method :parse_pretend_time

  # The token in a scanned +code+: a ticket page URL or a bare token. Nil for
  # anything else.
  def self.token_from(code)
    text = code.to_s.strip
    return text if text.match?(BARE_TOKEN)

    path = URI.parse(text).path
    path && path[URL_TOKEN, 1]
  rescue URI::InvalidURIError
    nil
  end
end

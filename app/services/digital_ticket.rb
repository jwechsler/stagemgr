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

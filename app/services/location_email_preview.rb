# The patron email for a sample order at one of a location's venues, as the
# HTML the patron would receive. The sample order is built inside a
# rolled-back transaction and the message is only rendered, never delivered.
# digital: true previews the same email for a digital-ticket order, at a venue
# that offers digital tickets.
class LocationEmailPreview
  # A problem the staff member can act on; the controller shows its message.
  class Error < StandardError; end

  KINDS = %w[confirmation reminder].freeze

  def self.render(location, venue_id, kind, recipient_email, digital: false)
    new(location, venue_id, kind, recipient_email, digital: digital).render
  end

  def initialize(location, venue_id, kind, recipient_email, digital: false)
    raise ArgumentError, "unknown preview kind: #{kind}" unless KINDS.include?(kind)

    @location = location
    @venue_id = venue_id
    @kind = kind
    @recipient_email = recipient_email
    @digital = digital
  end

  def render
    venue = preview_venue
    check_digital_venue(venue)
    html = nil
    SampleOrderBuilder.with_sample_order(default_theater, @recipient_email, { venue_id: venue.id },
                                         { digital_ticket: @digital }) do |order|
      html = browser_html(message_for(order).message)
    end
    html
  end

  private

  def check_digital_venue(venue)
    return if !@digital || venue.offers_digital_tickets?

    raise Error, "#{venue.name} does not offer digital tickets, so there is no digital ticket email to preview."
  end

  # The message's HTML with the digital ticket's QR code shown in a browser:
  # the mail refers to its inline attachment by a cid: URL, which only a mail
  # client can resolve, so the preview swaps in the attachment's own bytes as
  # a data URI.
  def browser_html(message)
    html = (message.html_part || message).decoded
    qr = message.attachments[DigitalTicket::QR_ATTACHMENT]
    return html unless qr

    data_uri = "data:#{qr.mime_type};base64,#{Base64.strict_encode64(qr.decoded)}"
    html.gsub(%(src="#{qr.url}"), %(src="#{data_uri}"))
  end

  def message_for(order)
    case @kind
    when 'confirmation' then OrderMailer.ticket_confirmation(order)
    # testing = true: the reminder's own date guard would skip a sample order.
    when 'reminder' then OrderMailer.performance_reminder(order, nil, nil, true)
    end
  end

  # The chosen venue must be one of the location's; without one, its first by name.
  def preview_venue
    venues = @location.venues
    return venues.find(@venue_id) if @venue_id.present?

    venues.order(:name).first ||
      raise(Error, 'Add a venue to this location first, so the sample has somewhere to be.')
  end

  def default_theater
    Theater.default_theater || raise(Error, 'No default theater is set up, so there is nowhere to build the sample.')
  end
end

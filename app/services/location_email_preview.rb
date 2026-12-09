# The patron email for a sample order at one of a location's venues, as the
# HTML the patron would receive. The sample order is built inside a
# rolled-back transaction and the message is only rendered, never delivered.
class LocationEmailPreview
  # A problem the staff member can act on; the controller shows its message.
  class Error < StandardError; end

  KINDS = %w[confirmation reminder].freeze

  def self.render(location, venue_id, kind, recipient_email)
    new(location, venue_id, kind, recipient_email).render
  end

  def initialize(location, venue_id, kind, recipient_email)
    raise ArgumentError, "unknown preview kind: #{kind}" unless KINDS.include?(kind)

    @location = location
    @venue_id = venue_id
    @kind = kind
    @recipient_email = recipient_email
  end

  def render
    venue = preview_venue
    html = nil
    SampleOrderBuilder.with_sample_order(default_theater, @recipient_email, { venue_id: venue.id }) do |order|
      html = message_for(order).body.to_s
    end
    html
  end

  private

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

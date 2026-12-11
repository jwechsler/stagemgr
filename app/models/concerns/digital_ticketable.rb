# Digital tickets on a TicketOrder: whether the order may be emailed as a QR
# code instead of held for pickup, the token that QR carries, and how the
# order was fulfilled (scanned at the door or printed at the box office).
module DigitalTicketable
  extend ActiveSupport::Concern

  FULFILLED_VIA_DIGITAL = 'digital'.freeze
  FULFILLED_VIA_PAPER = 'paper'.freeze
  # Random bytes in a ticket token (32 URL-safe characters).
  TICKET_TOKEN_BYTES = 24
  # Statuses in which a digital order is being placed or held: the buyer has
  # given an address by then. NEW is still being filled in, and a FULFILLED
  # order is resaved by the scan and print paths, which must never fail on it.
  EMAIL_CHECKED_STATUSES = [Order::HOLD, Order::PROCESSING, Order::PROCESSED].freeze

  included do
    # Normalised before validation (so the email check sees the final choice)
    # and again before save (for saves that skip validation). Whatever a form
    # posts, the server applies the one rule: an order that cannot be digital
    # is pickup.
    before_validation :normalize_digital_ticket
    before_save :normalize_digital_ticket
    before_save :issue_ticket_token, if: -> { digital_ticket? && ticket_token.blank? }

    validate :digital_ticket_email_present, if: :digital_ticket_email_check?
  end

  # The venue offers digital tickets, someone attends in person and no ticket
  # class on the order requires pickup. Reads line items in memory, so it
  # works on an order not yet saved.
  def digital_ticket_available?
    return false unless attends_in_person?
    return false if pickup_only_ticket_classes.any?

    venue = performance&.production&.venue
    venue.present? && venue.offers_digital_tickets?
  end

  # Ticket classes on the order that must be picked up at the box office.
  def pickup_only_ticket_classes
    counted_ticket_line_items.filter_map(&:ticket_class).select(&:requires_pickup?).uniq
  end

  # Records how and when the order was fulfilled; the caller saves.
  def stamp_fulfillment(via, at: Time.current)
    self.fulfilled_via = via
    self.fulfilled_at = at
  end

  # :digital, :paper or nil, for the order page and reports.
  def fulfillment_method
    return :digital if fulfilled_via == FULFILLED_VIA_DIGITAL
    return nil unless fulfilled?
    return :paper if fulfilled_via == FULFILLED_VIA_PAPER
    # LEGACY: ticket orders fulfilled before digital tickets have no
    # fulfilled_via, and every one of them was printed. Not dead code.
    return :paper if fulfilled_via.blank? && contains_printable_tickets?

    nil
  end

  private

  def counted_ticket_line_items
    ticket_line_items.reject(&:marked_for_destruction?).select { |li| li.ticket_count.to_i.positive? }
  end

  def normalize_digital_ticket
    self.digital_ticket = false if digital_ticket? && !digital_ticket_available?
  end

  # Issued the first time the order is saved as digital and kept from then
  # on, even if the order is switched to pickup. Not orders.uuid, which public
  # forms post as the seat-hold key.
  def issue_ticket_token
    self.ticket_token = SecureRandom.urlsafe_base64(TICKET_TOKEN_BYTES)
  end

  # Checked when the order is placed, held, or switched to digital, not on
  # every later save of a settled order.
  def digital_ticket_email_check?
    digital_ticket? && EMAIL_CHECKED_STATUSES.include?(status) &&
      (will_save_change_to_digital_ticket? || will_save_change_to_status? || will_save_change_to_address_id?)
  end

  def digital_ticket_email_present
    return if address&.real_email?

    errors.add(:base, 'A digital ticket needs an email address to send it to.')
  end
end

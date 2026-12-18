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
  # Statuses in which a ticket no longer admits anyone.
  DOOR_INVALID_STATUSES = [Order::REFUNDED, Order::CANCELED, Order::EXCHANGED, Order::SPLIT].freeze

  included do
    # Every scan of this order's ticket. The foreign key nullifies on delete.
    has_many :ticket_scans, foreign_key: :order_id, inverse_of: :order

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

    venue_offers_digital_tickets?
  end

  # Box office entry only: an order that would go out digital but has no real
  # email address. Admin::TicketOrdersController#create makes it pickup
  # instead of letting digital_ticket_email_present refuse it; every other
  # path keeps that validation. False for an order that cannot be digital
  # anyway (pickup-only class, venue), which normalize_digital_ticket
  # switches silently.
  def digital_ticket_without_email?
    digital_ticket? && digital_ticket_available? && !address&.real_email?
  end

  def venue_offers_digital_tickets?
    venue = performance&.production&.venue
    venue.present? && venue.offers_digital_tickets?
  end

  # The order page shows the delivery line in its Tickets box for an order
  # that is digital, or that someone attends in person at a venue offering
  # digital tickets.
  def digital_ticket_choice_shown?
    digital_ticket? || (attends_in_person? && venue_offers_digital_tickets?)
  end

  # The box office may change the choice on a Hold, Processed or Unclaimed order.
  def digital_ticket_choice_editable?
    (fulfillable? || status == Order::HOLD) && digital_ticket_choice_shown?
  end

  # The order page's "Issue Digital Ticket" link: a pickup order whose choice
  # may change, that can be digital and has an email to send the ticket to.
  def can_issue_digital_ticket?
    return false if digital_ticket? || address.nil?

    digital_ticket_choice_editable? && digital_ticket_available? && address.real_email?
  end

  # The order page's "Issue Paper Ticket" link: a digital order whose choice
  # may change.
  def can_issue_paper_ticket?
    digital_ticket? && digital_ticket_choice_editable?
  end

  # Ticket classes on the order that must be picked up at the box office
  # (Physical Only admission).
  def pickup_only_ticket_classes
    counted_ticket_line_items.filter_map(&:ticket_class).select(&:physical_only?).uniq
  end

  # What the door sees for this order, for the mail, the public ticket page
  # and the scanner: the seat labels of its in-person tickets when the
  # production has reserved seating, otherwise only the count of in-person,
  # seat-holding tickets. Seat labels come the same way as in the seating
  # paragraph of the confirmation and the order reports.
  def door_seating
    if performance&.production&.has_reserved_seating?
      { seating: 'reserved', seats: seats.map { |sa| sa.seat.location }.sort }
    else
      { seating: 'general', ticket_count: box_office_ticket_count }
    end
  end

  # The name the order is held under, as the box office knows it: for the
  # public ticket page and the scanner.
  def door_holder_name
    hold_under.presence || address&.full_name
  end

  # The ticket's standing at the door, as the public ticket page shows it:
  # :ready (a digital order to scan), :used (already fulfilled),
  # :see_box_office (switched to pickup, on hold, unclaimed, or mid-change)
  # or :not_valid (refunded, canceled, exchanged or split away).
  def door_status
    return :not_valid if DOOR_INVALID_STATUSES.include?(status)
    return :used if fulfilled?
    return :ready if digital_ticket? && processed?

    :see_box_office
  end

  # The patron needs paper after all: the order becomes box office pickup
  # (its token is kept, but the door no longer admits it) and is saved.
  # Staff then print it through the usual fulfill path.
  def switch_to_pickup!
    update!(digital_ticket: false)
  end

  # Records how and when the order was fulfilled; the caller saves.
  def stamp_fulfillment(via, at: Time.current)
    self.fulfilled_via = via
    self.fulfilled_at = at
  end

  # FULFILLED with nothing printed and nothing scanned: the time only, no
  # method. The caller saves. Used by PrintBatchJob for orders it does not
  # print and by fulfill_without_printing!.
  def mark_fulfilled_without_printing
    self.status = Order::FULFILLED
    stamp_fulfillment(nil)
  end

  # The order page's Fulfill without printing: staff hand over tickets without
  # the printer (working from the Print Tickets list), so no print job is
  # queued. The save runs the usual
  # FULFILLED callbacks (follow-up task, attendance, house count).
  def fulfill_without_printing!
    mark_fulfilled_without_printing
    save!
  end

  # :digital, :paper or nil, for the order page and reports. Kept on an
  # Unclaimed order, which was scanned or printed before it was unclaimed.
  def fulfillment_method
    case fulfilled_via
    when FULFILLED_VIA_DIGITAL then :digital
    when FULFILLED_VIA_PAPER then :paper
    end
  end

  private

  def counted_ticket_line_items
    ticket_line_items.reject(&:marked_for_destruction?).select { |li| li.ticket_count.to_i.positive? }
  end

  # The order-intrinsic rules (someone attends in person, no pickup-only
  # class) apply on every save. The venue rule applies only when the order is
  # becoming digital or changing where it is: see venue_check_due?.
  def normalize_digital_ticket
    return unless digital_ticket?

    self.digital_ticket = false unless digital_ticket_kept_on_save?
  end

  def digital_ticket_kept_on_save?
    return false unless attends_in_person?
    return false if pickup_only_ticket_classes.any?

    !venue_check_due? || venue_offers_digital_tickets?
  end

  # A digital_ticket visit block removed (or narrowed to other venues) after
  # the sale must not void tickets already sold: an order saved as digital
  # keeps its code. The venue is checked only for a new order (including an
  # exchange or split copy), a switch to digital, or a move to another
  # performance.
  def venue_check_due?
    new_record? || will_save_change_to_digital_ticket? || will_save_change_to_performance_id?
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

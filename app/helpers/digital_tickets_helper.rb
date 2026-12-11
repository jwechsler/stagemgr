# Wording shared by the digital ticket in order mail and the public ticket page.
module DigitalTicketsHelper
  DOOR_STATUS_MESSAGES = {
    ready: 'Ready to scan. Show this code at the door.',
    used: 'This ticket has already been used.',
    see_box_office: 'Please see the box office for this order.',
    not_valid: 'This ticket is no longer valid.'
  }.freeze

  # "2 tickets · Seats C-4, C-5", or "2 tickets" for general admission.
  def digital_ticket_seating_line(order)
    count = pluralize(order.box_office_ticket_count, 'ticket')
    seats = order.door_seating[:seats]
    return count if seats.blank?

    "#{count} · #{seats.one? ? 'Seat' : 'Seats'} #{seats.join(', ')}"
  end

  # The name the order is held under, as the box office knows it.
  def digital_ticket_holder_name(order)
    order.hold_under.presence || order.address&.full_name
  end

  def digital_ticket_status_message(order)
    DOOR_STATUS_MESSAGES.fetch(order.door_status)
  end

  # The QR image source in mail: the inline attachment, or a data URI where
  # the message has none (a page rendering the partial outside a mailer).
  def digital_ticket_qr_src(order)
    attachment = attachments[DigitalTicket::QR_ATTACHMENT] if respond_to?(:attachments)
    attachment&.url || DigitalTicket::QrCode.new(DigitalTicket.url_for(order)).data_uri
  end
end

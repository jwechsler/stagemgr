# Helpers for the digital ticket in order mail.
module DigitalTicketsHelper
  # "2 tickets · Seats C-4, C-5", or "2 tickets" for general admission.
  def digital_ticket_seating_line(order)
    count = pluralize(order.box_office_ticket_count, 'ticket')
    seats = order.door_seating[:seats]
    return count if seats.blank?

    "#{count} · #{seats.one? ? 'Seat' : 'Seats'} #{seats.join(', ')}"
  end

  # The QR image source in mail: the inline attachment, or a data URI where
  # the message has none (a page rendering the partial outside a mailer).
  def digital_ticket_qr_src(order)
    attachment = attachments[DigitalTicket::QR_ATTACHMENT] if respond_to?(:attachments)
    attachment&.url || DigitalTicket::QrCode.new(DigitalTicket.url_for(order)).data_uri
  end
end

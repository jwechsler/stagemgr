# Helpers for the digital ticket in order mail.
module DigitalTicketsHelper
  # "2 tickets": the order line carries the count only; the seats are in the
  # seating sentence further down the email.
  def digital_ticket_count_line(order)
    pluralize(order.box_office_ticket_count, 'ticket')
  end

  # The QR image source in mail: the inline attachment, or a data URI where
  # the message has none (a page rendering the partial outside a mailer).
  def digital_ticket_qr_src(order)
    attachment = attachments[DigitalTicket::QR_ATTACHMENT] if respond_to?(:attachments)
    attachment&.url || DigitalTicket::QrCode.new(DigitalTicket.url_for(order)).data_uri
  end
end

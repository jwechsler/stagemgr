# Helpers for the digital ticket in order mail.
module DigitalTicketsHelper
  # "2 tickets": the order line carries the count only; the seats are in the
  # seating sentence further down the email.
  def digital_ticket_count_line(order)
    pluralize(order.box_office_ticket_count, 'ticket')
  end

  # The public ticket page's performance line once the order is admitted:
  # "Thursday, December 17 2026 7:30PM".
  def digital_ticket_performance_line(performance)
    "#{performance.performance_date.to_formatted_s(:long_with_day_of_week)} " \
      "#{performance.performance_at.to_formatted_s(:hour_min).strip}"
  end

  # What the public ticket page lists once the order is admitted, from the
  # same door_seating the scanner reads: a label and the reserved seat labels
  # ("Your seats", ["A-1", "A-2"]), or a general admission label and no seats.
  # Reserved seating with no seat labels has no label, so no empty heading.
  def digital_ticket_seating(order)
    seating = order.door_seating
    if seating[:seating] == 'reserved'
      seats = seating[:seats]
      label = seats.one? ? 'Your seat' : 'Your seats' if seats.any?
      { label: label, seats: seats }
    else
      { label: "General admission · #{pluralize(seating[:ticket_count], 'ticket')}", seats: [] }
    end
  end

  # The QR image source in mail: the inline attachment, or a data URI where
  # the message has none (a page rendering the partial outside a mailer).
  def digital_ticket_qr_src(order)
    attachment = attachments[DigitalTicket::QR_ATTACHMENT] if respond_to?(:attachments)
    attachment&.url || DigitalTicket::QrCode.new(DigitalTicket.url_for(order)).data_uri
  end
end

# Included automatically by OrderMailer (and by view specs under
# order_mailer/).
module OrderMailerHelper
  # The confirmation's wheelchair sentences for a reserved-seating order,
  # one per state in use, e.g. "A wheelchair space is set for A-06." and
  # "We have noted that you will transfer from your wheelchair at A-07, A-08."
  def wheelchair_seating_sentences(order)
    remain = wheelchair_seat_locations(order, &:wheelchair?)
    transfer = wheelchair_seat_locations(order, &:transfer?)
    [(remain_sentence(remain) if remain.any?),
     ("We have noted that you will transfer from your wheelchair at #{transfer.join(', ')}." if transfer.any?)].compact
  end

  private

  def wheelchair_seat_locations(order, &)
    order.seats.select(&).map { |sa| sa.seat.location }.sort
  end

  def remain_sentence(locations)
    subject = locations.one? ? 'A wheelchair space is' : 'Wheelchair spaces are'
    "#{subject} set for #{locations.join(', ')}."
  end
end

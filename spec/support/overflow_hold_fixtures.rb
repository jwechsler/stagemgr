# A reserved-seating performance whose 8-seat map has two wheelchair blocks,
# for OverflowHold specs:
#
#   w1a, w1b  wheelchair  W1
#   r1        removable   W1
#   o1        overflow    W1
#   w2        wheelchair  W2
#   o2        overflow    W2
#   p1, p2    plain seats (no feature, no block)
#
#   require Rails.root.join('spec/support/overflow_hold_fixtures')
#   include OverflowHoldFixtures
module OverflowHoldFixtures
  LAYOUT = {
    w1a: [Seat::WHEELCHAIR, 'W1'], w1b: [Seat::WHEELCHAIR, 'W1'], r1: [Seat::REMOVABLE, 'W1'],
    o1: [Seat::OVERFLOW, 'W1'], w2: [Seat::WHEELCHAIR, 'W2'], o2: [Seat::OVERFLOW, 'W2'],
    p1: [nil, nil], p2: [nil, nil]
  }.freeze

  def block_performance(performance_date: Date.current + 3.days)
    performance = FactoryBot.create(:reserved_seating, performance_date: performance_date)
    seats = performance.production.seat_map.seats.order(:id).to_a
    LAYOUT.values.zip(seats).each { |(feature, block), seat| seat.update!(feature: feature, block_code: block) }
    SeatAssignment.available_seat_assignments(performance)
    performance
  end

  # Role name => that seat's assignment on +performance+, freshly read.
  def block_seats(performance)
    by_seat = SeatAssignment.where(performance_id: performance.id).index_by(&:seat_id)
    seats = performance.production.seat_map.seats.order(:id).to_a
    LAYOUT.keys.zip(seats).to_h.transform_values { |seat| by_seat.fetch(seat.id) }
  end

  def book!(assignment, status: SeatAssignment::ASSIGNED, wheelchair: true, uuid: SecureRandom.uuid, order: nil)
    assignment.update_columns(status: status, order_uuid: order&.uuid || uuid, order_id: order&.id,
                              accessibility: wheelchair ? SeatAssignment::WHEELCHAIR : nil)
    assignment
  end

  # Seat labels for block W1 in layout order, so "nearest in label order"
  # (OverflowHoldBlockPlan) is deterministic: the factory's AA<n> sequence
  # does not sort numerically.
  W1_LABELS = { w1a: 'A-06', w1b: 'A-07', r1: 'A-08', o1: 'A-09' }.freeze

  def label_block!(seats, labels = W1_LABELS)
    labels.each { |role, label| seats[role].seat.update!(location: label) }
  end

  # Makes +role+ (a plain seat) a second overflow seat of block W1 labelled +label+.
  def second_overflow!(seats, role: :p1, label: 'A-10')
    seats[role].seat.update!(feature: Seat::OVERFLOW, block_code: 'W1', location: label)
  end

  def status_of(assignment)
    assignment.reload.status
  end

  # A PROCESSED order holding exactly +assignments+, one linked line item per
  # seat, with the wheelchair flag (remains in the chair) on the ones in
  # +wheelchair+ and the transfer flag on the ones in +transfer+.
  def seated_order(performance, *assignments, wheelchair: [], transfer: [], status: Order::PROCESSED)
    order = with_seats_restored(performance) do
      FactoryBot.create(:ticket_order, :for_a_single_ticket, performance: performance)
    end
    seat_class = order.ticket_line_items.first.ticket_class
    order.ticket_line_items.to_a.each(&:destroy)
    assignments.each do |sa|
      sa.update_columns(status: SeatAssignment::ASSIGNED, order_uuid: order.uuid, order_id: order.id,
                        ticket_class_id: seat_class.id,
                        accessibility: accessibility_for(sa, wheelchair, transfer))
      order.ticket_line_items.create!(ticket_class: seat_class, ticket_count: 1, seat_assignment_id: sa.id)
    end
    order.update_columns(status: status)
    TicketOrder.find(order.id)
  end

  def accessibility_for(assignment, wheelchair, transfer)
    return SeatAssignment::WHEELCHAIR if wheelchair.include?(assignment)

    SeatAssignment::TRANSFER if transfer.include?(assignment)
  end

  # The ticket order factory seats an order on whatever seat it finds first,
  # booked or not; put every seat of the performance back as it was.
  SEAT_COLUMNS = %i[status order_uuid order_id ticket_class_id accessibility].freeze

  def with_seats_restored(performance)
    before = SeatAssignment.where(performance_id: performance.id).pluck(:id, *SEAT_COLUMNS)
    result = yield
    before.each do |id, *values|
      SeatAssignment.where(id: id).update_all(SEAT_COLUMNS.zip(values).to_h)
    end
    result
  end

  # An order row with a uuid and no seats or line items (a checkout in progress).
  def bare_order(performance, status: Order::NEW)
    order = FactoryBot.build(:ticket_order, performance: performance, status: status)
    order.save!(validate: false)
    order
  end
end

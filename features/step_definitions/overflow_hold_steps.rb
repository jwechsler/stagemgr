# Steps for features/overflow_seat_holds.feature: automatic house holds on
# overflow seats while their block's wheelchair seat is booked with a
# wheelchair (OverflowHold). Seat lookup (map_seat, seat_link) and the ticket
# dialog steps come from public_seating_steps.rb.

def overflow_assignment(perf_code)
  Performance.find_by!(performance_code: perf_code).seat_assignments.find_by!(seat: @overflow_seat)
end

Given(/^seat (\d+) of the "(.*?)" map is a wheelchair seat in block "(.*?)"$/) do |number, production_name, block|
  @wheelchair_seat = map_seat(production_name, number.to_i)
  @wheelchair_seat.update!(feature: Seat::WHEELCHAIR, block_code: block)
end

Given(/^seat (\d+) of the "(.*?)" map is an overflow seat in block "(.*?)"$/) do |number, production_name, block|
  @overflow_seat = map_seat(production_name, number.to_i)
  @overflow_seat.update!(feature: Seat::OVERFLOW, block_code: block)
end

Given(/^the overflow seat is sold to another order for "(.*?)"$/) do |perf_code|
  overflow_assignment(perf_code).update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid)
end

# A completed (Processed, cash-paid) order on the wheelchair seat with the
# wheelchair box ticked, finished through the real completion entry point
# SeatAssignment.assign_seats_to_saved_order rather than a browser checkout.
# The factory seats the order on the first open seat, so its seat is moved
# to the wheelchair seat before completion.
Given(/^a cash-paid order for the wheelchair seat on "(.*?)" is completed with a wheelchair space$/) do |perf_code|
  performance = Performance.find_by!(performance_code: perf_code)
  adult = performance.production.ticket_classes.find_by!(class_code: 'ADULT')
  line_item = FactoryBot.build(:ticket_line_item, ticket_class: adult, ticket_count: 1)
  @ticket_order = FactoryBot.create(:ticket_order, :paid_with_cash, performance: performance,
                                                                    ticket_line_items: [line_item])
  performance.seat_assignments.where(order_uuid: @ticket_order.uuid)
             .update_all(status: SeatAssignment::AVAILABLE, order_uuid: nil, order_id: nil,
                         ticket_class_id: nil, accessibility: nil)
  assignment = performance.seat_assignments.find_by!(seat: @wheelchair_seat)
  assignment.update_columns(status: SeatAssignment::TEMPORARY, order_uuid: @ticket_order.uuid,
                            ticket_class_id: adult.id, accessibility: SeatAssignment::WHEELCHAIR)
  @ticket_order.ticket_line_items.first.update_columns(seat_assignment_id: assignment.id)
  SeatAssignment.assign_seats_to_saved_order(@ticket_order.uuid)
  expect(assignment.reload.status).to eq(SeatAssignment::ASSIGNED)
end

Then(/^the overflow seat is (held by the house|available|still sold) for "(.*?)"$/) do |state, perf_code|
  expected = { 'held by the house' => SeatAssignment::BROKEN, 'available' => SeatAssignment::AVAILABLE,
               'still sold' => SeatAssignment::ASSIGNED }.fetch(state)
  assignment = overflow_assignment(perf_code)
  expect(assignment.status).to eq(expected)
  expect(assignment.order_uuid).to be_nil if state == 'held by the house'
end

# Drawn like a taken seat: no circle.available to pick, cross visible.
Then(/^the overflow seat shows as taken on the map and seat (\d+) of the "(.*?)" map is open$/) \
do |number, production_name|
  open_seat = map_seat(production_name, number.to_i)
  expect(page).to have_css("#seatingmap circle.available[data-location='#{open_seat.location}']")
  expect(page).to have_css("#seatingmap circle.unavailable[data-location='#{@overflow_seat.location}']",
                           visible: :all)
  expect(page).to have_no_css("#seatingmap circle.available[data-location='#{@overflow_seat.location}']")
  expect(seat_link(@overflow_seat)).to have_css('path.seat-x', visible: true)
end

Then(/^the overflow seat shows its wheelchair icon$/) do
  expect(seat_link(@overflow_seat)).to have_css('use.seat-icon', visible: true)
end

Then(/^the overflow seat is open on the map$/) do
  expect(page).to have_css("#seatingmap circle.available[data-location='#{@overflow_seat.location}']")
  expect(seat_link(@overflow_seat)).to have_no_css('path.seat-x', visible: true)
end

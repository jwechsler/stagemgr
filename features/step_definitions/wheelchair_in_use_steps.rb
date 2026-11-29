# Steps for features/admin_wheelchair_in_use.feature: the order page's
# "Wheelchair" switch (Admin::TicketOrdersController#set_wheelchair)
# and the staff-only markers on the Change Seating map. The wheelchair and
# overflow seat steps come from overflow_hold_steps.rb, map_seat from
# public_seating_steps.rb, Change Seating from change_seating_steps.rb.

STAFF_MARKER_CLASSES = %w[seat--removable seat--overflow].freeze
STAFF_LEGEND_LABELS = %w[Removable Overflow].freeze
# Retired staff markers: a seat another order holds with a wheelchair now looks
# like any other taken seat, on the staff map as on the public one.
RETIRED_WHEELCHAIR_MARKER_CLASSES = %w[seat--wheelchair-in-use seat--wheelchair-transfer].freeze
RETIRED_WHEELCHAIR_LEGEND_LABELS = ['Wheelchair in use', 'Wheelchair user, transfers'].freeze
# Each state of the order page's switch and the button that selects it.
WHEELCHAIR_SWITCH_BUTTONS = { 'remains in wheelchair' => 'Remains in chair', 'transfers to seat' => 'Transfers',
                              'not in use' => 'Not in use' }.freeze

def staff_circle(seat, modifier)
  "#change-seats #seatingmap circle.#{modifier}[data-location='#{seat.location}']"
end

Given(/^seat (\d+) of the "(.*?)" map is a removable seat in block "(.*?)"$/) do |number, production_name, block|
  @removable_seat = map_seat(production_name, number.to_i)
  @removable_seat.update!(feature: Seat::REMOVABLE, block_code: block)
end

# A PROCESSED, cash-paid order holding exactly the given seat, built like
# add_to_order_steps.rb's processed order but on a chosen seat (the order
# factory could seat it on any open seat). Keeps the previous order as
# @first_order.
Given(/^a processed order for seat (\d+) of the "(.*?)" map at "(.*?)" paid in cash$/) \
do |number, production_name, perf_code|
  performance = Performance.find_by!(performance_code: perf_code)
  ticket_class = performance.production.ticket_classes.find_by!(class_code: 'ADULT')
  cash = CashPaymentType.find_or_create_by!(display_name: 'Cash') { |type| type.allow_for_box_office = true }
  assignment = performance.seat_assignments.find_by!(seat: map_seat(production_name, number.to_i))
  expect(assignment.status).to eq(SeatAssignment::AVAILABLE)
  @first_order = @order
  @order = TicketOrder.new(status: Order::NEW, performance: performance, payment_type: cash,
                           address: FactoryBot.create(:address))
  assignment.update!(status: SeatAssignment::ASSIGNED, order_uuid: @order.uuid, ticket_class_id: ticket_class.id)
  @order.ticket_line_items.build(ticket_class: ticket_class, ticket_count: 1, seat_assignment_id: assignment.id)
  @order.save!
  @order.payments << CashPayment.new(amount: @order.total_due, payment_type: cash)
  @order.update!(status: Order::PROCESSED)
  assignment.update_columns(order_id: @order.id)
  expect(assignment.reload).to have_attributes(status: SeatAssignment::ASSIGNED, accessibility: nil)
  @original_seat_ids = [assignment.id]
end

Given(/^that order's wheelchair seat is in use$/) do
  @order.performance.seat_assignments.find_by!(seat: @wheelchair_seat).set_wheelchair!(SeatAssignment::WHEELCHAIR)
end

# The current state in words, and a button for each of the other two.
Then(/^the wheelchair switch shows the wheelchair seat "(#{WHEELCHAIR_SWITCH_BUTTONS.keys.join('|')})"$/o) do |state|
  expect(page).to have_css('.wheelchair-switch__label', exact_text: 'Wheelchair:')
  seat_line = find('.wheelchair-switch__seat', text: @wheelchair_seat.location)
  expect(seat_line).to have_css('.wheelchair-switch__state', exact_text: state)
  WHEELCHAIR_SWITCH_BUTTONS.each do |button_state, label|
    if button_state == state
      expect(seat_line).to have_no_button(label)
    else
      expect(seat_line).to have_button(label)
    end
  end
end

Then(/^the notice says (the wheelchair space was set|the wheelchair space was removed|the patron transfers)(?: and the overflow seat (is now held|is back on sale))?$/) \
do |change, outcome|
  location = @wheelchair_seat.location
  message = { 'the wheelchair space was set' => "Wheelchair space set for #{location}.",
              'the wheelchair space was removed' => "Wheelchair space removed from #{location}.",
              'the patron transfers' => "#{location}: patron transfers from a wheelchair." }.fetch(change)
  expect(page).to have_content(message)
  if outcome
    expect(page).to have_content("Overflow seat #{@overflow_seat.location} #{outcome}.")
  else
    ['is now held', 'is back on sale'].each do |held_or_freed|
      expect(page).to have_no_content("Overflow seat #{@overflow_seat.location} #{held_or_freed}.")
    end
  end
end

Then(/^the page warns that the overflow seat is already booked on the first order$/) do
  expect(page).to have_content("Overflow seat #{@overflow_seat.location} is already booked on order " \
                               "##{@first_order.id}. Reseat that patron.")
end

Then(/^the notice says the removable seat is now held and nothing needs reseating$/) do
  expect(page).to have_content("Seat #{@removable_seat.location} is now held.")
  expect(page).to have_no_content('Reseat that patron')
end

Then(/^the order page lists its seat but has no wheelchair switch$/) do
  location = SeatAssignment.find(@original_seat_ids.first).seat.location
  expect(page).to have_css('#seatinglist', text: location)
  expect(page).to have_no_css('.wheelchair-switch')
  WHEELCHAIR_SWITCH_BUTTONS.each_value { |label| expect(page).to have_no_button(label) }
end

Then(/^Change Seating shows the wheelchair in use as a taken seat and marks the overflow and removable seats$/) do
  expect(page).to have_css(staff_circle(@wheelchair_seat, 'unavailable'))
  RETIRED_WHEELCHAIR_MARKER_CLASSES.each do |modifier|
    expect(page).to have_no_css("#change-seats #seatingmap circle.#{modifier}", visible: :all)
  end
  expect(page).to have_css(staff_circle(@overflow_seat, 'seat--overflow'))
  expect(page).to have_css(staff_circle(@removable_seat, 'seat--removable'))
  [@wheelchair_seat, @overflow_seat, @removable_seat].each do |seat|
    circle = find("#change-seats #seatingmap circle[data-location='#{seat.location}']", visible: :all)
    expect(circle).to have_css('title', text: seat.location, visible: :all)
  end
end

Then(/^the Change Seating legend lists "Removable" and "Overflow" only$/) do
  STAFF_LEGEND_LABELS.each do |label|
    expect(page).to have_css('#change-seats .seat-legend__label', exact_text: label)
  end
  RETIRED_WHEELCHAIR_LEGEND_LABELS.each do |label|
    expect(page).to have_no_css('#change-seats .seat-legend__label', exact_text: label, visible: :all)
  end
end

Then(/^the public seat map has no staff markers$/) do
  expect(page).to have_css("#seatingmap circle[data-location='#{@removable_seat.location}']", visible: :all)
  expect(page).to have_css('.seat-legend__label', text: 'Wheelchair accessible')
  (STAFF_MARKER_CLASSES + RETIRED_WHEELCHAIR_MARKER_CLASSES).each do |modifier|
    expect(page).to have_no_css("#seatingmap circle.#{modifier}", visible: :all)
  end
  expect(page).to have_no_css('#seatingmap title', visible: :all)
  (STAFF_LEGEND_LABELS + RETIRED_WHEELCHAIR_LEGEND_LABELS).each do |label|
    expect(page).to have_no_css('.seat-legend__label', exact_text: label, visible: :all)
  end
end

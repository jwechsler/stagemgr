# Steps for the public order pages (features/public_reserved_seating.feature,
# features/public_order_scripts.feature), whose layout includes the frontend
# bundle. Seat picking and the latch come from seat_request_latch_steps.rb.

# Bundles no public order page includes.
PUBLIC_FORBIDDEN_BUNDLES = %w[application admin_application public_seating jquery reseating].freeze

Then(/^the order page loads frontend\.js and seat_assignment\.js once each and no admin or application bundle$/) do
  expect(page).to have_css('#seatingmap circle.available[data-assignment-id]')
  bundles = page_script_bundles
  expect(bundles.count('frontend')).to eq(1)
  expect(bundles.count('seat_assignment')).to eq(1)
  expect(bundles).to include('orders_common')
  expect(bundles & PUBLIC_FORBIDDEN_BUNDLES).to eq([])
end

Then(/^the order page loads frontend\.js once and no seat, admin or application bundle$/) do
  expect(page).to have_button('Review Order')
  bundles = page_script_bundles
  expect(bundles.count('frontend')).to eq(1)
  expect(bundles & (PUBLIC_FORBIDDEN_BUNDLES + %w[seat_assignment seat_map])).to eq([])
end

# A bundle that failed to evaluate would leave its globals undefined.
Then(/^the seat picker's libraries are ready on the page's jQuery$/) do
  ready = page.evaluate_script(<<~JS)
    ({
      sameDollar: window.$ === window.jQuery,
      ujs: typeof jQuery.rails === 'object',
      foundation: typeof jQuery.fn.foundation === 'function',
      reveal: !!(window.Foundation && window.Foundation.Reveal),
      revealAlert: typeof window.revealAlert === 'function',
      seating: typeof window.initialize_seating_assignment === 'function'
    })
  JS
  expect(ready).to eq('sameDollar' => true, 'ujs' => true, 'foundation' => true, 'reveal' => true,
                      'revealAlert' => true, 'seating' => true)
end

# Stops the form's real submission (a handler on the form runs before the
# document-level jquery_ujs one), so the page stays put while jquery_ujs
# disables the button for the submit it saw.
When(/^I press "([^"]*)" with the form's submission held back$/) do |label|
  button = find_button(label)
  page.execute_script(<<~JS, button)
    var form = $(arguments[0]).closest('form');
    form.on('submit.heldBack', function(e) { e.preventDefault(); });
  JS
  button.click
end

Then(/^jquery_ujs has disabled the "([^"]*)" button$/) do |label|
  expect(page).to have_button(label, disabled: true)
end

When(/^I release the held-back form and press "([^"]*)"$/) do |label|
  page.execute_script(<<~JS)
    $('form').off('submit.heldBack');
    $('form').each(function() { $.rails.enableFormElements($(this)); });
  JS
  click_button(label)
end

# One #reveal-confirm element serves every revealAlert and revealConfirm.
Then(/^the page has one notice dialog, saying "([^"]*)"$/) do |message|
  expect(page.document).to have_css(RevealConfirmHelpers::REVEAL_ALERT_MODE_SELECTOR, visible: true, text: message)
  expect(page.document).to have_css(RevealConfirmHelpers::REVEAL_CONFIRM_SELECTOR, count: 1, visible: :all)
end

# Seat features and taken seats on the live map
# (app/views/seat_assignments/_seat_map_svg.html.haml). The cross and icon are
# shown or hidden by the stylesheet from the circle's state class, so these
# check what a real browser displays, not just the markup.
def map_seat(production_name, number)
  Production.find_by!(name: production_name).seat_map.seats.order(:seat_number).to_a.fetch(number - 1)
end

def seat_link(seat)
  find("#seatingmap circle[data-location='#{seat.location}']", visible: :all).find(:xpath, '..', visible: :all)
end

Given(/^seat (\d+) of the "(.*?)" map is a wheelchair seat$/) do |number, production_name|
  @wheelchair_seat = map_seat(production_name, number.to_i)
  @wheelchair_seat.update!(feature: Seat::WHEELCHAIR, block_code: 'W1')
end

Given(/^seat (\d+) of the "(.*?)" map is sold to another order for "(.*?)"$/) do |number, production_name, perf_code|
  @sold_seat = map_seat(production_name, number.to_i)
  Performance.find_by!(performance_code: perf_code).seat_assignments.find_by!(seat: @sold_seat)
             .update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid)
end

Then(/^the wheelchair seat shows its wheelchair icon$/) do
  expect(seat_link(@wheelchair_seat)).to have_css('use.seat-icon', visible: true)
end

Then(/^the sold seat shows its cross and seat (\d+) of the "(.*?)" map does not$/) do |number, production_name|
  open_seat = map_seat(production_name, number.to_i)
  expect(page).to have_css("#seatingmap circle.available[data-location='#{open_seat.location}']")
  expect(seat_link(@sold_seat)).to have_css('path.seat-x', visible: true)
  expect(seat_link(open_seat)).to have_css('path.seat-x', visible: false)
  expect(seat_link(open_seat)).to have_no_css('path.seat-x', visible: true)
end

Then(/^the seat map legend lists "(.*?)" and "(.*?)"$/) do |first, second|
  within('#seatingmap figcaption.seat-legend') do
    expect(page).to have_css('.seat-legend__label', text: first, visible: true)
    expect(page).to have_css('.seat-legend__label', text: second, visible: true)
  end
end

# The ticket-type dialog's wheelchair choice
# (app/views/seat_assignments/_ticket_class_selector.html.haml): three radios,
# shown only for a featured seat (wheelchair, removable or overflow). The
# public order page and admin order entry share the dialog and
# seat_assignment.js.
WHEELCHAIR_CHOICE_RADIOS = { 'not using a wheelchair' => 'convert-accessible-none',
                             'transfer to the seat' => 'convert-accessible-transfer',
                             'remain in my wheelchair' => 'convert-accessible-wheelchair' }.freeze
WHEELCHAIR_CHOICE_LABELS = ['I am not using a wheelchair', 'I use a wheelchair and will transfer to the seat',
                            'I will remain in my wheelchair'].freeze
PICKED_SEAT_ACCESSIBILITY = { 'with a wheelchair space' => SeatAssignment::WHEELCHAIR,
                              'with a transfer from a wheelchair' => SeatAssignment::TRANSFER,
                              'without a wheelchair space' => nil }.freeze

When(/^I open the ticket dialog for seat (\d+) of the "(.*?)" map$/) do |number, production_name|
  seat = map_seat(production_name, number.to_i)
  circle = find("#seatingmap circle.available[data-location='#{seat.location}']")
  @picked_seat_id = circle['data-assignment-id'].to_i
  circle.click
  expect(page).to have_css('#ticket-modal #seat-location', visible: true, text: seat.location)
end

When(/^I close the ticket dialog$/) do
  find('#ticket-modal .close-button').click
  expect(page).to have_no_css('#ticket-modal', visible: true)
end

When(/^I choose to (remain in my wheelchair|transfer to the seat)$/) do |choice|
  within('#ticket-modal') { choose(WHEELCHAIR_CHOICE_RADIOS.fetch(choice)) }
end

When(/^I select "(.*?)" in the ticket dialog$/) do |class_name|
  within('#ticket-modal') { find('#ticket-selector .grid-x', text: class_name).find_link('Select').click }
  expect(page).to have_no_css('#ticket-modal', visible: true)
end

Then(/^the ticket dialog offers the wheelchair choices, with "not using a wheelchair" selected$/) do
  within('#ticket-modal #accessible') do
    expect(page).to have_css('legend', visible: true, text: 'can be used with or without a wheelchair')
    WHEELCHAIR_CHOICE_LABELS.each { |label| expect(page).to have_css('label', visible: true, exact_text: label) }
    WHEELCHAIR_CHOICE_RADIOS.each do |choice, id|
      expect(page).to have_field(id, visible: true, checked: choice == 'not using a wheelchair')
    end
  end
end

Then(/^the ticket dialog does not offer the wheelchair choices$/) do
  within('#ticket-modal') do
    expect(page).to have_css('#ticket-selector', visible: true)
    expect(page).to have_no_css('#accessible', visible: true)
    WHEELCHAIR_CHOICE_RADIOS.each_value { |id| expect(page).to have_no_field(id, visible: true) }
  end
end

# The ticket row is drawn from the reserve response, so the hold is committed
# once it shows.
Then(/^the picked seat is held (#{PICKED_SEAT_ACCESSIBILITY.keys.join('|')})$/o) do |state|
  expect(page).to have_css("#ticket-display .ticket_line_item[data-seat-assignment-id='#{@picked_seat_id}']")
  assignment = SeatAssignment.find(@picked_seat_id)
  expect(assignment.status).to eq(SeatAssignment::TEMPORARY)
  expect(assignment.accessibility).to eq(PICKED_SEAT_ACCESSIBILITY.fetch(state))
end

Then(/^the picked seat is sold (with a wheelchair space|with a transfer from a wheelchair)$/) do |state|
  assignment = SeatAssignment.find(@picked_seat_id)
  expect(assignment.status).to eq(SeatAssignment::ASSIGNED)
  expect(assignment.accessibility).to eq(PICKED_SEAT_ACCESSIBILITY.fetch(state))
end

# Lets the admin order page and refund steps find the order just bought.
Given(/^the picked seat's order is the ticket order$/) do
  @ticket_order = TicketLineItem.find_by!(seat_assignment_id: @picked_seat_id).order
end

# The confirmation is sent later by the order's ticket_confirmation
# OutreachTask; render the same mail here.
Then(/^the order's confirmation email says "(.*?)" the picked seat$/) do |text|
  order = TicketLineItem.find_by!(seat_assignment_id: @picked_seat_id).order
  expect(order.tasks.map(&:method_symbol)).to include('ticket_confirmation')
  location = SeatAssignment.find(@picked_seat_id).seat.location
  mail = OrderMailer.ticket_confirmation(order)
  body = (mail.html_part || mail).body.decoded
  expect(body).to include("#{text} #{location}.")
end

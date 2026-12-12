# Steps for features/digital_tickets.feature: the delivery choice (digital
# ticket by email or box office pickup) on public checkout, box office entry
# and the order page, and the public ticket page at /t/<token>.

DIGITAL_BLOCK_TITLE = 'Your Ticket at the Door'.freeze
DIGITAL_BLOCK_BODY = 'Show this code at the door.'.freeze

def digital_test_production
  Production.find_by!(production_code: 'TEST')
end

def last_ticket_order
  TicketOrder.order(:id).last
end

# The confirmation goes out from the order's scheduled ticket_confirmation
# task (run by a worker in production), so the step runs that task now.
def confirmation_mail_for(order)
  task = order.reload.tasks.find { |t| t.method_symbol == 'ticket_confirmation' }
  expect(task).to be_present, "Order #{order.id} has no ticket_confirmation task"
  task.run!
  mails = ActionMailer::Base.deliveries.select do |mail|
    mail.to == [order.address.email] && mail.subject.start_with?("Your reservation ##{order.id} ")
  end
  expect(mails).not_to be_empty, "No confirmation email for order #{order.id}; " \
                                 "subjects sent: #{ActionMailer::Base.deliveries.map(&:subject).inspect}"
  mails.last
end

def mail_html(mail)
  (mail.html_part || mail).body.decoded
end

Given(/^the venue offers digital tickets$/) do
  venue = digital_test_production.venue
  FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue],
                                                   title: DIGITAL_BLOCK_TITLE, body: DIGITAL_BLOCK_BODY)
end

Given(/^the "([^"]*)" ticket class must be picked up at the box office$/) do |class_code|
  TicketClass.find_by!(class_code: class_code).update!(requires_pickup: true)
end

Then(/^I should see the delivery choice with "([^"]*)" selected$/) do |label|
  expect(page).to have_css('fieldset.delivery-choice')
  expect(page).to have_checked_field(label)
end

Then(/^I should not see the delivery choice$/) do
  expect(page).to have_no_css('fieldset.delivery-choice')
  expect(page).to have_no_field('Email me a digital ticket')
end

Then(/^the order should be a digital ticket$/) do
  order = last_ticket_order
  expect(order.digital_ticket).to be(true)
  expect(order.ticket_token).to be_present
  @order = order
end

Then(/^the order should be for box office pickup$/) do
  order = last_ticket_order
  expect(order.digital_ticket).to be(false)
  @order = order
end

Then(/^the confirmation email should contain the digital ticket$/) do
  html = mail_html(confirmation_mail_for(@order))
  expect(html).to include(DIGITAL_BLOCK_TITLE)
  expect(html).to include(DIGITAL_BLOCK_BODY)
  expect(html).to include("/t/#{@order.ticket_token}")
end

Then(/^the confirmation email should not contain a digital ticket$/) do
  html = mail_html(confirmation_mail_for(@order))
  expect(html).not_to include(DIGITAL_BLOCK_TITLE)
  expect(html).not_to include('/t/')
end

When(/^I clear the patron's email$/) do
  field = page.has_field?('Email', disabled: false) ? find_field('Email') : find('.email')
  field.set('')
end

# Posts digital whatever the form shows: re-enables and checks the digital
# radio that delivery_choice.js disabled, as a stale or tampered form could.
When(/^I force the digital ticket choice$/) do
  page.execute_script(<<~JS)
    var radio = document.querySelector('.delivery-choice__digital');
    radio.disabled = false;
    radio.checked = true;
  JS
end

Then(/^I should see the pickup-only notice for "([^"]*)"$/) do |class_name|
  expect(page).to have_css('.delivery-choice__pickup-notice', visible: true,
                                                              text: "#{class_name} tickets must be picked up at the box office, " \
                                                                    'so this order cannot be a digital ticket.')
end

Then(/^the digital ticket choice should be disabled$/) do
  expect(page).to have_css('.delivery-choice__digital[disabled]')
end

Then(/^no ticket order should have been placed$/) do
  expect(TicketOrder.where(status: [Order::PROCESSED, Order::FULFILLED])).to be_empty
end

Given(/^a processed digital ticket order for performance "([^"]*)" exists$/) do |perf_code|
  performance = Performance.find_by!(performance_code: perf_code)
  address = FactoryBot.create(:address, email: 'digital@example.com')
  order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash,
                            performance: performance, address: address)
  order.hold_under = 'Digital Patron'
  order.status = Order::PROCESSED
  order.digital_ticket = true
  order.save!
  expect(order.reload.digital_ticket).to be(true)
  @order = order
end

When(/^I visit the admin page for the digital order$/) do
  @using_admin_interface = true
  visit admin_ticket_order_path(@order)
end

# Fulfill sends the order to the printer as a PrintBatchJob (Resque, on the
# in-memory fakeredis in test); the job marks it Fulfilled once tktprint
# accepts it, so here it is still Processed, switched to pickup, and queued.
Then(/^the digital order should be switched to pickup and queued for printing$/) do
  @order.reload
  expect(@order.digital_ticket).to be(false)
  expect(@order.ticket_token).to be_present
  expect(@order.status).to eq(Order::PROCESSED)
  queued = Resque.peek(:batch_printing, 0, 100)
  queued = [queued].compact unless queued.is_a?(Array)
  print_jobs = queued.select { |job| job['class'] == 'PrintBatchJob' && job['args'].last.include?(@order.id) }
  expect(print_jobs.size).to eq(1), "Expected one PrintBatchJob for order #{@order.id}, queued: #{queued.inspect}"
end

When(/^I visit the ticket page for the digital order$/) do
  @order_before_visit = @order.reload.attributes
  visit digital_ticket_path(@order.ticket_token)
end

When(/^I visit the ticket page for an unknown token$/) do
  visit digital_ticket_path('no-such-token')
end

Then(/^I should see the digital ticket for that order$/) do
  performance = @order.performance
  expect(page).to have_css('.digital-ticket__title', text: performance.production.name)
  expect(page).to have_content(performance.performance_date.to_formatted_s(:long_ordinal))
  expect(page).to have_content(performance.performance_time.to_formatted_s(:hour_min))
  expect(page).to have_content("Order ##{@order.id} under Digital Patron")
  expect(page).to have_content("#{@order.box_office_ticket_count} tickets")
  expect(page).to have_content(DigitalTicketsHelper::DOOR_STATUS_MESSAGES.fetch(:ready))
  expect(page).to have_css('img.digital-ticket__code[src^="data:image/"]')
end

Then(/^the digital order should be unchanged$/) do
  expect(@order.reload.attributes).to eq(@order_before_visit)
  expect(@order.ticket_scans).to be_empty
end

Then(/^I should get the not-found page$/) do
  expect(page.status_code).to eq(404)
  expect(page).to have_no_css('.digital-ticket')
end

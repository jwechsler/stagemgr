# Steps for the Fulfill Selected button on the admin orders list
# (app/views/admin/orders/index.html.haml), which asks before it posts.

FULFILL_SELECTED_QUESTION = 'Fulfill selected orders?'.freeze
FULFILL_SELECTED_ACCEPT_LABEL = 'Fulfill'.freeze

Given(/^a processed pickup order for "([^"]*) ([^"]*)" at performance "([^"]*)" exists$/) do |first, last, perf_code|
  performance = Performance.find_by!(performance_code: perf_code)
  address = FactoryBot.create(:address, full_name: "#{first} #{last}", first_name: first, last_name: last)
  order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash,
                            performance: performance, address: address)
  order.status = Order::PROCESSED
  order.save!
  expect(order.reload.status).to eq(Order::PROCESSED)
  expect(order.digital_ticket).to be(false)
  @order = order
end

# Clicks the Status cell: the first cell is the Responsive expand control,
# which the table's select option excludes.
When(/^I select the order for "([^"]*)" in the orders list$/) do |name|
  row = find('#order-listing tbody tr', text: name)
  row.find('td:nth-child(5)').click
  expect(row).to match_css('tr.selected')
end

When(/^I (confirm|cancel) fulfilling the selected orders$/) do |answer|
  if answer == 'confirm'
    accept_reveal_confirm(FULFILL_SELECTED_QUESTION, accept_label: FULFILL_SELECTED_ACCEPT_LABEL)
  else
    dismiss_reveal_confirm(FULFILL_SELECTED_QUESTION)
  end
end

# PrintBatchJob args: batch id, order ids, printer handle.
def queued_print_jobs_for(order)
  queued = Array.wrap(Resque.peek(:batch_printing, 0, 100))
  queued.select { |job| job['class'] == 'PrintBatchJob' && job['args'][1].include?(order.id) }
end

# The dialog has closed with nothing sent; wait for any request the table
# itself makes so a stray fulfill post would have landed before the check.
Then(/^the order should still be Processed with nothing queued for printing$/) do
  expect(page).to have_no_css('#order-listing_processing', visible: true)
  expect(@order.reload.status).to eq(Order::PROCESSED)
  expect(queued_print_jobs_for(@order)).to be_empty
end

# The POST is AJAX; the table redraws once it returns. The print job marks
# the order Fulfilled when tktprint accepts it, which Resque does not run
# in test, so the order is queued rather than Fulfilled.
Then(/^the order should be queued for printing$/) do
  expect(page).to have_no_css('#order-listing_processing', visible: true)
  # Deterministic wait on the server side effect of the AJAX POST.
  Timeout.timeout(Capybara.default_max_wait_time) do
    sleep 0.1 while queued_print_jobs_for(@order).empty?
  end
  expect(queued_print_jobs_for(@order).size).to eq(1)
end

Given(/^a location "([^"]*)" exists with venues "([^"]*)" and "([^"]*)"$/) do |name, *venue_names|
  location = FactoryBot.create(:location, name: name, pickup_point: 'front desk')
  venue_names.each { |venue_name| FactoryBot.create(:venue, name: venue_name, location: location) }
end

Given(/^the home location is named "([^"]*)"$/) do |name|
  (Location.home || FactoryBot.create(:location, home: true)).update!(name: name)
end

Given(/^the location "([^"]*)" has visit blocks "([^"]*)" and "([^"]*)"$/) do |name, *titles|
  location = Location.find_by!(name: name)
  titles.each { |title| FactoryBot.create(:visit_block, location: location, title: title) }
end

When(/^I fill in the visit block text with "([^"]*)"$/) do |text|
  fill_in_markdown 'visit_block_body', with: text
end

Then(/^the visit blocks should be listed in the order "([^"]*)"$/) do |titles|
  expected = titles.split(/,\s*/)
  listed = all('#visit-blocks tbody tr').map { |row| row.all('td')[1].text.strip }

  expect(listed).to eq(expected)
end

Then(/^I should not see a "([^"]*)" link$/) do |link_text|
  expect(page).to have_no_link(link_text, exact: true)
end

Then(/^the visit block "([^"]*)" should apply to "([^"]*)"$/) do |title, applies_to|
  row = find('#visit-blocks tbody tr', text: title)

  expect(row.all('td')[2].text.strip).to eq(applies_to)
end

When(/^I follow "([^"]*)" for the visit block "([^"]*)"$/) do |link_text, title|
  find('#visit-blocks tbody tr', text: title).click_link(link_text)
end

Then(/^the venue page should list the visit blocks "([^"]*)"$/) do |titles|
  listed = all('ol#venue-visit-blocks li').map { |item| item.text.strip }

  expect(listed).to eq(titles.split(/,\s*/))
end

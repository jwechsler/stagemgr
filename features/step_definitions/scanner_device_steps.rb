# Steps for features/scanner_device_venues.feature: an administrator's
# scanner devices (usher phones) and the one venue each may be assigned to.

def scanner_device_named(name)
  ScannerDevice.find_by!(name: name)
end

Given(/^a paired scanner device "([^"]*)" for venue "([^"]*)" exists$/) do |name, venue_name|
  device = FactoryBot.create(:scanner_device, name: name, venue: Venue.find_by!(name: venue_name))
  ScannerDevice.pair!(device.issue_pairing_code!)
end

Given(/^the scanner device "([^"]*)" is revoked$/) do |name|
  scanner_device_named(name).revoke!
end

# A browser shows the first option of a select none of whose options is
# marked selected; rack_test's have_select(selected:) sees no selection then.
Then(/^"([^"]*)" should be selected for "([^"]*)"$/) do |option, field|
  options = find_field(field).all('option')
  shown = options.find { |o| o[:selected] } || options.first

  expect(shown.text).to eq(option)
end

Then(/^I should (not )?see the pairing QR$/) do |negated|
  if negated
    expect(page).to have_no_css('img.scanner-pairing__qr')
  else
    expect(page).to have_css('img.scanner-pairing__qr')
  end
end

Then(/^the scanner device "([^"]*)" should be listed with venue "([^"]*)"$/) do |name, venue_name|
  row = find('table.scanner-devices tbody tr', text: name)

  expect(row.all('td')[1].text.strip).to eq(venue_name)
end

Then(/^the scanner device "([^"]*)" should still be paired$/) do |name|
  expect(scanner_device_named(name)).to be_paired
end

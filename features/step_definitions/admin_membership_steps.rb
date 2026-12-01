# Steps for the admin Memberships list (/admin/memberships), a server-side
# datatable whose rows carry the membership id (DT_RowId).

Given(/^member "([^"]*) ([^"]*)" holds (?:an |a )?(\w+) membership "([^"]*)" on "([^"]*)" since "([^"]*)"$/) do |first_name, last_name, status, member_code, offer_name, since|
  member = FactoryBot.create(:address, first_name: first_name, last_name: last_name,
                                       full_name: "#{first_name} #{last_name}")
  FactoryBot.create(:membership, member_code: member_code, status: status, address: member,
                                 membership_offer: MembershipOffer.find_by!(name: offer_name),
                                 member_since: Date.parse(since))
end

def membership_list_row(member_code)
  membership = Membership.find_by!(member_code: member_code)
  "#membership-listing tbody tr[id='#{membership.id}']"
end

# The cell under the named column header in the row for +member_code+.
def membership_list_cell(member_code, header)
  headers = all('#membership-listing thead th').map { |th| th.text.strip }
  index = headers.index(header)
  raise "No \"#{header}\" column in the memberships list; found #{headers.inspect}" if index.nil?

  find(membership_list_row(member_code)).find("td:nth-child(#{index + 1})")
end

Then(/^the memberships list should show "([^"]*)" with:$/) do |member_code, table|
  expect(page).to have_css(membership_list_row(member_code), wait: 15)
  table.rows_hash.each do |header, value|
    expect(membership_list_cell(member_code, header)).to have_text(value)
  end
end

# Membership#duration_months counts to today for an Active membership, so the
# figure changes with the calendar; the cell must be a whole number of months
# and match the model's own count.
Then(/^the memberships list should show the months "([^"]*)" has been a member$/) do |member_code|
  cell = membership_list_cell(member_code, 'Duration (months)')
  expect(cell.text.strip).to match(/\A\d+\z/)
  expect(cell.text.strip.to_i).to eq(Membership.find_by!(member_code: member_code).duration_months)
end

Then(/^the memberships list should (|not )offer "([^"]*)" for "([^"]*)"$/) do |inverse, link_text, member_code|
  expect(page).to have_css(membership_list_row(member_code), wait: 15)
  within(membership_list_row(member_code)) do
    if inverse.empty?
      expect(page).to have_link(link_text)
    else
      expect(page).to have_no_link(link_text)
    end
  end
end

Then(/^the memberships list should (|not )include "([^"]*)"$/) do |inverse, member_code|
  if inverse.empty?
    expect(page).to have_css(membership_list_row(member_code), wait: 15)
  else
    expect(page).to have_no_css(membership_list_row(member_code), wait: 15)
  end
end

When(/^I filter the memberships list by status "([^"]*)"$/) do |label|
  within('.table-choice-filter') { click_button label }
  expect(page).to have_css('.table-choice-filter button[aria-pressed="true"]', text: label)
  step 'I wait for the datatable to load'
end

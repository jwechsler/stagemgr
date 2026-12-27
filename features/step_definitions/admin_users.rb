Given(/^a theater user "(.*?)" exists$/) do |username|
  user = FactoryBot.create(:user, email: username)
  user.theaters << Theater.first
  user.save
end

Given(/^I set the status to "(.*?)"$/) do |_arg1|
  select 'Inactive', from: 'Status'
end

Given(/^I sign in as user "(.*?)" with password "(.*?)"$/) do |email, password|
  fill_in :Email, with: email
  fill_in :Password, with: password
  click_button 'Login'
end

Then(/^user "(.*?)" should be a box office user still linked to a theater$/) do |email|
  user = User.find_by!(email: email)
  expect(user.permission_level).to eq(User::BOXOFFICE)
  expect(user.theaters).not_to be_empty
end

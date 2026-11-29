# Steps for committing a typed toolbar value in the seat map editor when focus
# leaves the box. Values are typed with real keystrokes and never followed by
# Enter or Tab, so the browser's own mousedown -> blur -> click ordering is
# what applies them.

# A point on the plotted map well below the row of seats (y = 200).
EDITOR_BACKGROUND_X = 600
EDITOR_BACKGROUND_Y = 700

def editor_toolbar_input(box)
  find("##{box.downcase}-input")
end

When(/^I type "(.*?)" in the editor's (Zone|Block) box$/) do |value, box|
  input = editor_toolbar_input(box)
  input.click
  # Move to the end, erase what the box shows, then type the new value.
  input.send_keys(:end, *([:backspace] * input.value.length), value)
  expect(input.value).to eq(value)
end

When(/^I click into the editor's Zone box$/) do
  editor_toolbar_input('Zone').click
end

When(/^I press (Escape|Enter) in the editor's Zone box$/) do |key|
  editor_toolbar_input('Zone').send_keys(key.downcase.to_sym)
end

When(/^I click the second seat in the seat map editor$/) do
  click_editor_seat(editor_seats.second)
end

When(/^I click the background of the seat map editor$/) do
  click_editor_seat(Struct.new(:origin_x, :origin_y).new(EDITOR_BACKGROUND_X, EDITOR_BACKGROUND_Y))
end

Then(/^the editor's Zone box should show "(.*?)"$/) do |value|
  expect(page).to have_field('zone-input', with: value, disabled: false)
end

Then(/^the seat map editor should have no seats selected$/) do
  expect(page).to have_field('zone-input', with: '', disabled: true)
end

Then(/^the editor's Undo button should be disabled$/) do
  expect(page).to have_button('Undo', disabled: true)
end

Then(/^the first seat should be in zone "(.*?)" and the second in zone "(.*?)"$/) do |first, second|
  expect(editor_seats.first(2).map(&:zone)).to eq([first, second])
end

# Steps for adding a seat in the seat map editor with Cmd-click (macOS) or
# Ctrl-click (Windows, Linux) on an empty spot of the map. Points are given in
# map coordinates (the plotted map is EDITOR_MAP_WIDTH x EDITOR_MAP_HEIGHT with
# a row of seats at y = 200, radius EDITOR_SEAT_RADIUS).

# The platform's add-seat modifier. On macOS a Ctrl-click is a secondary
# click (Firefox fires contextmenu, button 2) and the editor deliberately adds
# nothing, so the add gesture there is Cmd; elsewhere it is Ctrl.
EDITOR_PLATFORM_ADD_KEY = RUBY_PLATFORM.include?('darwin') ? :meta : :control
EDITOR_ADD_MODIFIERS = { 'Cmd/Ctrl' => EDITOR_PLATFORM_ADD_KEY, 'Cmd' => :meta }.freeze
# Clicked map coordinates come back through a screen pixel and the editor's
# scale, so they may be off by one after rounding.
EDITOR_CLICK_TOLERANCE = 1

# Viewport position of map point (x, y). The editor scales the map to fit the
# stage with no pan offset until the user zooms or pans (see
# click_editor_seat). Viewport coordinates, not element offsets: WebDriver
# measures element offsets from the element's in-view centre, which moves when
# the stage runs past the bottom of the window.
def editor_viewport_point(map_x, map_y)
  rect = page.evaluate_script(<<~JS)
    (() => {
      const r = document.querySelector('#seatmap-editor .konvajs-content').getBoundingClientRect();
      return { left: r.left, top: r.top, width: r.width, height: r.height };
    })()
  JS
  scale = [rect['width'].to_f / EDITOR_MAP_WIDTH, rect['height'].to_f / EDITOR_MAP_HEIGHT].min
  [(rect['left'] + (map_x * scale)).round, (rect['top'] + (map_y * scale)).round]
end

# Clicks map point (x, y) holding the given Selenium modifier keys.
def click_editor_map_point(map_x, map_y, *modifiers)
  find('#seatmap-editor .konvajs-content') # wait for the stage
  vx, vy = editor_viewport_point(map_x, map_y)
  action = page.driver.browser.action
  modifiers.each { |key| action.key_down(key) }
  action.move_to_location(vx, vy).click
  modifiers.reverse_each { |key| action.key_up(key) }
  action.perform
end

# The label the editor should give the next added seat: the row's highest
# number (seats added this scenario included) plus one, advanced past any
# label already on the map.
def expected_new_editor_seat(row)
  added = @added_editor_seats || []
  numbers = editor_seats.where(row: row).pluck(:seat_number) + added.pluck(:number)
  labels = editor_seats.pluck(:location) + added.pluck(:label)
  number = numbers.max + 1
  number += 1 while labels.include?("#{row}#{number}")
  { row: row, number: number, label: "#{row}#{number}" }
end

def expect_editor_box_near(box, expected)
  value = find("##{box}-input").value
  expect(value).to match(/\A\d+\z/)
  expect(value.to_i).to be_within(EDITOR_CLICK_TOLERANCE).of(expected)
end

Given(/^the label the next added seat would get is taken by the first seat of the seat map for venue "(.*?)"$/) do |venue_name|
  seats = Venue.find_by!(name: venue_name).seat_maps.first.seats
  @taken_editor_label = "AA#{seats.where(row: 'AA').maximum(:seat_number) + 1}"
  seats.order(:seat_number).first.update!(location: @taken_editor_label)
end

# Labels in the style "A-01": row, dash, seat number zero-padded to two digits.
def dashed_editor_label(row, number)
  "#{row}-#{number.to_s.rjust(2, '0')}"
end

# The seat the editor should add on a dash-labelled map: the row's highest
# number (seats added this scenario included) plus one, advanced past any
# label already on the map.
def expected_new_dashed_editor_seat(row)
  added = @added_editor_seats || []
  numbers = editor_seats.where(row: row).pluck(:seat_number) + added.pluck(:number)
  labels = editor_seats.pluck(:location) + added.pluck(:label)
  number = numbers.max + 1
  number += 1 while labels.include?(dashed_editor_label(row, number))
  { row: row, number: number, label: dashed_editor_label(row, number) }
end

Given(/^the seats of the seat map for venue "(.*?)" are labelled "A-01", "A-02" and so on in row "A"$/) do |venue_name|
  Venue.find_by!(name: venue_name).seat_maps.first.seats.order(:seat_number).each_with_index do |seat, index|
    seat.update!(row: 'A', seat_number: index + 1, location: dashed_editor_label('A', index + 1))
  end
end

Given(/^the last seat of the seat map for venue "(.*?)" is in row "(.*?)" and holds the label row "A" would get next$/) do |venue_name, row|
  seats = Venue.find_by!(name: venue_name).seat_maps.first.seats
  last = seats.order(:seat_number).last
  @taken_editor_label = dashed_editor_label('A', last.seat_number)
  last.update!(row: row, seat_number: 1, location: @taken_editor_label)
end

When(%r{^I (Cmd/Ctrl|Cmd)-click the map at (\d+), (\d+) in the dash-labelled seat map editor$}) do |modifier, x, y|
  expected = expected_new_dashed_editor_seat('A').merge(x: x.to_i, y: y.to_i)
  click_editor_map_point(x.to_i, y.to_i, EDITOR_ADD_MODIFIERS.fetch(modifier))
  expect(page).to have_css('#editor-status:not(.error)', text: "Added seat #{expected[:label]}")
  (@added_editor_seats ||= []) << expected
end

When(%r{^I (Cmd/Ctrl|Cmd)-click the map at (\d+), (\d+) in the seat map editor$}) do |modifier, x, y|
  expected = expected_new_editor_seat('AA').merge(x: x.to_i, y: y.to_i)
  click_editor_map_point(x.to_i, y.to_i, EDITOR_ADD_MODIFIERS.fetch(modifier))
  expect(page).to have_css('#editor-status:not(.error)', text: "Added seat #{expected[:label]}")
  (@added_editor_seats ||= []) << expected
end

When(/^I click the map at (\d+), (\d+) in the seat map editor$/) do |x, y|
  click_editor_map_point(x.to_i, y.to_i)
end

When(%r{^I Cmd/Ctrl-click the second seat in the seat map editor$}) do
  seat = editor_seats.second
  click_editor_map_point(seat.origin_x, seat.origin_y, EDITOR_PLATFORM_ADD_KEY)
end

When(%r{^I Cmd/Ctrl-drag on the map from (\d+), (\d+) to (\d+), (\d+) in the seat map editor$}) do |x1, y1, x2, y2|
  find('#seatmap-editor .konvajs-content') # wait for the stage
  start_x, start_y = editor_viewport_point(x1.to_i, y1.to_i)
  end_x, end_y = editor_viewport_point(x2.to_i, y2.to_i)
  page.driver.browser.action
      .key_down(EDITOR_PLATFORM_ADD_KEY)
      .move_to_location(start_x, start_y)
      .click_and_hold
      .move_to_location((start_x + end_x) / 2, (start_y + end_y) / 2)
      .move_to_location(end_x, end_y)
      .release
      .key_up(EDITOR_PLATFORM_ADD_KEY)
      .perform
end

When(/^I note the position of the seat map editor canvas$/) do
  @editor_canvas_top = page.evaluate_script(
    "document.querySelector('#seatmap-editor canvas').getBoundingClientRect().top"
  )
end

Then(/^the seat map editor canvas should not have moved$/) do
  top = page.evaluate_script("document.querySelector('#seatmap-editor canvas').getBoundingClientRect().top")
  expect(top).to eq(@editor_canvas_top)
end

Then(/^the toolbar should show the added seat with the map's standard radius$/) do
  seat = @added_editor_seats.last
  expect(page).to have_field('label-input', with: seat[:label], disabled: false)
  expect(page).to have_field('row-input', with: seat[:row])
  expect(page).to have_field('number-input', with: seat[:number].to_s)
  expect(page).to have_field('radius-input', with: EDITOR_SEAT_RADIUS.to_s)
  expect_editor_box_near('x', seat[:x])
  expect_editor_box_near('y', seat[:y])
  expect(page).to have_select('feature-input', selected: 'none')
  expect(page).to have_field('block-input', with: '')
end

Then(/^the added seat's label should not be the taken label$/) do
  expect(@added_editor_seats.last[:label]).not_to eq(@taken_editor_label)
  expect(@added_editor_seats.last[:label]).to eq("AA#{@taken_editor_label.delete_prefix('AA').to_i + 1}")
end

Then(/^the editor's Label box should show the second seat's label$/) do
  expect(page).to have_field('label-input', with: editor_seats.second.location, disabled: false)
end

# Label and Number are single-seat boxes: "mult." and disabled means more
# than one seat is selected.
Then(/^the editor's (Label|Number) box should show "(.*?)" and be disabled$/) do |box, value|
  expect(page).to have_field("#{box.downcase}-input", with: value, disabled: true)
end

Then(/^the editor's Row box should show "(.*?)"$/) do |value|
  expect(page).to have_field('row-input', with: value, disabled: false)
end

Then(/^the editor's Save button should be disabled$/) do
  expect(page).to have_button('Save', disabled: true)
end

Then(/^the seat map should have (\d+) seats including the added seats? in zone "(.*?)"$/) do |count, zone|
  expect(editor_seats.count).to eq(count.to_i)
  @added_editor_seats.each do |added|
    seat = editor_seats.find_by!(location: added[:label])
    expect([seat.row, seat.seat_number, seat.zone, seat.width, seat.height, seat.feature, seat.block_code])
      .to eq([added[:row], added[:number], zone, EDITOR_SEAT_RADIUS, EDITOR_SEAT_RADIUS, nil, nil])
    expect(seat.origin_x).to be_within(EDITOR_CLICK_TOLERANCE).of(added[:x])
    expect(seat.origin_y).to be_within(EDITOR_CLICK_TOLERANCE).of(added[:y])
  end
end

Then(/^the editor's Label box should show the added seat's label and its Number box the added seat's number$/) do
  seat = @added_editor_seats.last
  expect(page).to have_field('label-input', with: seat[:label], disabled: false)
  expect(page).to have_field('number-input', with: seat[:number].to_s)
end

Then(/^the added seat should be numbered one past the taken label's number$/) do
  taken_number = @taken_editor_label[/\d+\z/].to_i
  expect(@added_editor_seats.last).to include(number: taken_number + 1, label: dashed_editor_label('A', taken_number + 1))
end

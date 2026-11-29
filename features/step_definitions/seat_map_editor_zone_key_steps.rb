# Steps for the zone key under the seat map editor toolbar (ul#zone-key),
# which seat_map_editor/zone_key.js fills with one entry per zone on the map,
# in zone order, then one entry for the lock badge. The seat fills and lock
# badges themselves are drawn on the canvas and cannot be asserted here.

EDITOR_ZONE_KEY_LOCK_TEXT = 'has tickets; cannot be deleted'.freeze
# The key's swatch draws the zone colour at the seat fill's opacity.
EDITOR_ZONE_KEY_SWATCH_ALPHA = '0.8'.freeze

def editor_seat_map_for(venue_name)
  Venue.find_by!(name: venue_name).seat_maps.first
end

# '#RRGGBB' from ZoneHelper::ZONE_PALETTE -> the browser's computed
# 'rgba(r, g, b, 0.8)' for the swatch background.
def zone_key_swatch_color(palette_index)
  hex = ZoneHelper::ZONE_PALETTE.fetch(palette_index)
  r, g, b = [1, 3, 5].map { |i| hex[i, 2].to_i(16) }
  "rgba(#{r}, #{g}, #{b}, #{EDITOR_ZONE_KEY_SWATCH_ALPHA})"
end

Given(/^the seats of the seat map for venue "(.*?)" are all in zone "(.*?)"$/) do |venue_name, zone|
  editor_seat_map_for(venue_name).seats.find_each { |seat| seat.update!(zone: zone) }
end

Given(/^the first (\d+) seats of the seat map for venue "(.*?)" are in zone "(.*?)"$/) do |count, venue_name, zone|
  editor_seat_map_for(venue_name).seats.order(:seat_number).limit(count.to_i).each { |seat| seat.update!(zone: zone) }
end

Given(/^the seat map for venue "(.*?)" is (not )?presented as zoned$/) do |venue_name, negated|
  editor_seat_map_for(venue_name).update!(present_as_zoned: negated.nil?)
end

When(/^I enter "(.*?)" in the editor's Zone box$/) do |value|
  input = find('#zone-input')
  input.set(value)
  input.send_keys(:enter)
end

When(/^I press Undo in the seat map editor$/) do
  click_button 'Undo'
end

# Table columns: label (the entry's text) and palette (index into
# ZoneHelper::ZONE_PALETTE for its swatch). The lock entry is checked last.
Then(/^the zone key should list:$/) do |table|
  rows = table.hashes
  expect(page).to have_css('#zone-key > li.zone-key__item', count: rows.size + 1)
  rows.each_with_index do |row, index|
    expect(page).to have_css("#zone-key > li.zone-key__item:nth-child(#{index + 1}) .zone-key__label",
                             exact_text: row['label'])
  end
  expect(page).to have_css("#zone-key > li.zone-key__item:nth-child(#{rows.size + 1})[data-lock='true'] " \
                           '.zone-key__label', exact_text: EDITOR_ZONE_KEY_LOCK_TEXT)

  colors = page.evaluate_script(<<~JS)
    Array.from(document.querySelectorAll('#zone-key > li.zone-key__item[data-zone] .zone-key__swatch'))
         .map((swatch) => getComputedStyle(swatch).backgroundColor)
  JS
  expect(colors).to eq(rows.map { |row| zone_key_swatch_color(row['palette'].to_i) })
end

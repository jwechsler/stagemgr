# Marks drawn over the seats of a live seat map (order pages and the admin
# seat pickers): the wheelchair icon on wheelchair, removable and overflow
# seats (Seat#accessible?) and the cross shown on a taken seat. Both are
# sized from the seat's radius, because the map SVG scales by its viewBox
# and seat radii differ from map to map.
module SeatMapHelper
  # The editor's wheelchair artwork. Keep SEAT_GLYPH_BOX,
  # SEAT_GLYPH_STROKE_WIDTH and WHEELCHAIR_PATH in sync with
  # app/javascript/seat_map_editor/feature_glyphs.js (GLYPH_BOX,
  # GLYPH_STROKE_WIDTH, WHEELCHAIR_PATH).
  SEAT_GLYPH_BOX = 24
  SEAT_GLYPH_STROKE_WIDTH = 2.4
  WHEELCHAIR_PATH = [
    'M11.2 4a1.2 1.2 0 1 1-2.4 0a1.2 1.2 0 1 1 2.4 0', # head
    'M10 8v7h6l3 5', # back, seat, lower leg
    'M10 11h5', # arm
    'M5 11.5A6 6 0 1 0 14.2 19' # wheel
  ].join.freeze

  WHEELCHAIR_SYMBOL_ID = 'seat-icon-wheelchair'.freeze

  # Each arm of the taken cross runs this fraction of the radius from the
  # seat's centre; its stroke is this fraction of the radius wide.
  SEAT_X_HALF_LENGTH = 0.35
  SEAT_X_STROKE_WIDTH = 0.18
  # The wheelchair icon's side, as a multiple of the radius.
  SEAT_ICON_SIZE = 1.4

  STAFF_FEATURE_MODIFIERS = { Seat::REMOVABLE => 'seat--removable', Seat::OVERFLOW => 'seat--overflow' }.freeze
  WHEELCHAIR_IN_USE_MODIFIER = 'seat--wheelchair-in-use'.freeze
  WHEELCHAIR_TRANSFER_MODIFIER = 'seat--wheelchair-transfer'.freeze
  STAFF_ACCESSIBILITY_TITLES = {
    SeatAssignment::WHEELCHAIR => 'wheelchair in use', SeatAssignment::TRANSFER => 'wheelchair user, transfers to seat'
  }.freeze
  STAFF_TITLE_SEPARATOR = ' · '.freeze

  # The <symbol> the seats' icons <use>; emit once per page, in the map's <defs>.
  def seat_wheelchair_symbol
    box = "0 0 #{SEAT_GLYPH_BOX} #{SEAT_GLYPH_BOX}"
    content_tag(:symbol, id: WHEELCHAIR_SYMBOL_ID, viewBox: box) do
      content_tag(:path, nil, d: WHEELCHAIR_PATH, fill: 'none', stroke: 'currentColor',
                              'stroke-width': SEAT_GLYPH_STROKE_WIDTH,
                              'stroke-linecap': 'round', 'stroke-linejoin': 'round')
    end
  end

  # Attributes of a seat's <circle>. The scripts read the data attributes and
  # flip the state class in the browser, so these are their contract. A zoned
  # map adds `seat--zoned` and the zone colour as a custom property, which
  # the stylesheet uses as the fill of an available seat.
  #
  # staff_modifiers (from #seat_staff_modifiers) are appended for the staff
  # view only; the public view passes none.
  def seat_circle_attributes(seat_assignment, state, seat_map, is_zoned, staff_modifiers: [])
    seat = seat_assignment.seat
    { class: [seat_classes(state, is_zoned), *staff_modifiers].join(' '), cx: seat.origin_x.to_s, cy: seat.origin_y.to_s, r: seat.width.to_s,
      'data-status': state, 'data-assignment-id': seat_assignment.id.to_s,
      'data-accessible': seat.accessible?.to_s, 'data-location': seat.location.to_s,
      'data-zone': seat.zone.to_s, style: (is_zoned ? zone_fill_style(seat.zone, seat_map) : nil) }
  end

  # Staff-only circle modifiers: the seat's feature where patrons cannot see
  # it (removable and overflow look like wheelchair to them), and
  # a wheelchair user on someone else's booking (remaining in the chair, or
  # transferring to the seat). Never for the public view: it would tell a
  # patron about other patrons.
  def seat_staff_modifiers(seat_assignment, order_uuid)
    seat = seat_assignment.seat
    [STAFF_FEATURE_MODIFIERS[seat.feature], wheelchair_user_modifier(seat_assignment, order_uuid)].compact
  end

  # Hover text (an SVG <title>) on the staff view for a featured seat or a
  # seat its block has given up (OverflowHold), e.g.
  # "A-09 · overflow · block W1 · held for a wheelchair in this block";
  # nil for any other seat.
  def seat_staff_title(seat_assignment)
    seat = seat_assignment.seat
    held_for_block = seat.block_code.present? && seat_assignment.house_held?
    return nil if seat.feature.blank? && !held_for_block

    [seat.location, seat.feature, ("block #{seat.block_code}" if seat.block_code.present?),
     ('held for a wheelchair in this block' if held_for_block),
     (STAFF_ACCESSIBILITY_TITLES[seat_assignment.accessibility] if seat.accessible?)].compact.join(STAFF_TITLE_SEPARATOR)
  end

  # A legend swatch: a 24-unit seat drawn with the map's classes. An ellipse,
  # not a circle, because the seat scripts bind to every `#seatingmap circle`.
  def seat_legend_swatch(state, zone: nil, seat_map: nil, modifiers: [])
    tag.ellipse(class: [seat_classes(state, zone.present?), *modifiers].join(' '), cx: 12, cy: 12, rx: 9, ry: 9,
                style: (zone.present? ? zone_fill_style(zone, seat_map) : nil))
  end

  # The taken cross for a seat centred at (center_x, center_y). The
  # stylesheet shows it only beside an unavailable seat.
  def seat_x_mark(center_x, center_y, radius)
    d = SEAT_X_HALF_LENGTH * radius.to_f
    x = center_x.to_f
    y = center_y.to_f
    path = "M#{seat_svg_number(x - d)} #{seat_svg_number(y - d)}L#{seat_svg_number(x + d)} #{seat_svg_number(y + d)}" \
           "M#{seat_svg_number(x - d)} #{seat_svg_number(y + d)}L#{seat_svg_number(x + d)} #{seat_svg_number(y - d)}"
    content_tag(:path, nil, class: 'seat-x', d: path,
                            'stroke-width': seat_svg_number(SEAT_X_STROKE_WIDTH * radius.to_f))
  end

  # The wheelchair icon for a seat centred at (center_x, center_y). Both
  # href forms: older Safari resolves only xlink:href.
  def seat_wheelchair_icon(center_x, center_y, radius)
    size = SEAT_ICON_SIZE * radius.to_f
    href = "##{WHEELCHAIR_SYMBOL_ID}"
    tag.use(class: 'seat-icon', href: href, 'xlink:href': href,
            x: seat_svg_number(center_x.to_f - (size / 2)), y: seat_svg_number(center_y.to_f - (size / 2)),
            width: seat_svg_number(size), height: seat_svg_number(size))
  end

  private

  def wheelchair_user_modifier(seat_assignment, order_uuid)
    return nil unless seat_assignment.seat.accessible? && seat_assignment.wheelchair_user?
    return nil unless order_uuid.blank? || seat_assignment.order_uuid != order_uuid

    seat_assignment.wheelchair? ? WHEELCHAIR_IN_USE_MODIFIER : WHEELCHAIR_TRANSFER_MODIFIER
  end

  def seat_classes(state, is_zoned)
    ['seat', state, ('seat--zoned' if is_zoned)].compact.join(' ')
  end

  # Map-unit coordinates to two decimals, without a trailing ".0".
  def seat_svg_number(value)
    rounded = value.round(2)
    rounded == rounded.to_i ? rounded.to_i.to_s : rounded.to_s
  end
end

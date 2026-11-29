module ZoneHelper
  # Fill palette for available seats on a zoned map. Ordered so the first few
  # zones on a map (the common case) get maximally distinct hues. A zone colour
  # only ever fills an *available* seat: the order's own seats stay green,
  # taken seats pale grey and the hovered seat yellow, so the palette avoids
  # green, grey and yellow and a zone can never be mistaken for a seat state.
  # The seat map editor draws the same colours as seat outlines instead.
  ZONE_PALETTE = %w[
    #E8720C #8E44AD #00838F #E53935 #283593
    #D81B60 #795548 #607D8B #EC407A #827717
  ].freeze

  # Per-map zone -> color assignment: colors are handed out by the zone's
  # position among the map's distinct zones (sorted), so a map never repeats
  # a color until it uses more zones than the palette holds. Adding/removing
  # a zone on a map can reshuffle colors (presentation-only, accepted).
  # Keep in sync with app/javascript/seat_map_editor/zone_colors.js.
  def zone_color(zone, seat_map)
    zones = zone_progression(seat_map)
    index = zones.index(zone.to_s) || 0
    ZONE_PALETTE[index % ZONE_PALETTE.size]
  end

  # Inline style for a zoned seat circle (which also carries the
  # `seat--zoned` class): the zone colour as a CSS custom property, which the
  # seat-map stylesheet uses as the fill of an available seat. A property
  # rather than an inline fill so the state classes the scripts flip in the
  # browser (assigned, hover, zone-blocked) still win.
  def zone_fill_style(zone, seat_map)
    "--zone-fill:#{zone_color(zone, seat_map)}"
  end

  # Heat ramp for the sales-by-zone heatmap: intensity is *relative* to the
  # best-selling zone (the max pct maps to the deepest color), so the display
  # answers "which zones are more popular than which" rather than "how sold
  # is the run". Single red hue; lightness carries the signal.
  def zone_heat_color(pct_sold, max_pct)
    intensity = max_pct.to_f.positive? ? (pct_sold.to_f / max_pct) : 0.0
    lightness = (93 - (intensity * 51)).round
    "hsl(6, 78%, #{lightness}%)"
  end

  # The map's distinct zones in sorted order — the progression that drives
  # color assignment. Memoized per request so rendering a full house doesn't
  # re-query per circle; the instance variable is that deliberate per-request
  # cache, not shared view state.
  # rubocop:disable Rails/HelperInstanceVariable
  def zone_progression(seat_map)
    @_zone_progressions ||= {}
    @_zone_progressions[seat_map.id] ||= seat_map.seats.distinct.pluck(:zone).sort
  end
  # rubocop:enable Rails/HelperInstanceVariable
end

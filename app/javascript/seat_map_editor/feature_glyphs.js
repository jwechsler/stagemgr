// Seat feature glyphs, drawn once here so the public seat maps can reuse the
// same artwork (as an SVG <symbol viewBox="0 0 GLYPH_BOX GLYPH_BOX"> with
// fill="none", stroke="currentColor", stroke-width=GLYPH_STROKE_WIDTH and
// round caps and joins). Keep GLYPH_BOX, GLYPH_STROKE_WIDTH and
// WHEELCHAIR_PATH in sync with app/helpers/seat_map_helper.rb, which draws
// the live seat maps.
//
// Wheelchair: an original stroke-only drawing on a GLYPH_BOX-unit square:
// head (a tiny circle the stroke fills in), back, arm, seat and leg, and a
// wheel open at the top right where the seat meets it.
export const GLYPH_BOX = 24
export const GLYPH_STROKE_WIDTH = 2.4
export const WHEELCHAIR_PATH =
  'M11.2 4a1.2 1.2 0 1 1-2.4 0a1.2 1.2 0 1 1 2.4 0' + // head
  'M10 8v7h6l3 5' + // back, seat, lower leg
  'M10 11h5' + // arm
  'M5 11.5A6 6 0 1 0 14.2 19' // wheel

// Lock (editor only: marks a seat with sold or held tickets, which cannot be
// deleted): an original filled drawing on the same GLYPH_BOX square, a body
// with a shackle band above it, meant to be filled and edged in a contrasting
// colour. The live maps do not draw it. The editor draws it at two sizes: at
// the wheelchair's scale, centred, on a seat with no feature mark, and as a
// small corner badge on a seat that has one.
export const LOCK_PATH =
  'M4 11h16v11H4z' + // body
  'M7 11V8a5 5 0 0 1 10 0v3h-3V8a2 2 0 0 0-4 0v3z' // shackle

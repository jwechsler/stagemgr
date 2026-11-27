// Feature and block markings drawn over each seat circle: a wheelchair glyph
// for wheelchair and removable seats (removable adds a dashed ring), an "O"
// for overflow, the block code as small text under the circle, and a lock
// badge on seats with sold or held tickets (not deletable). The white glyphs
// carry a thin dark edge so they read on every zone fill (the light palette
// colours give white alone under 3:1); the lock is dark with a white edge.
//
// They live on their own non-listening layer above the seats, so they never
// take clicks or drags and cost no hit-testing. Only seats with a feature, a
// block or a lock get a group; it follows its circle through the circle's x/y
// change events (single and group drags alike) and is rebuilt only when the
// seat's feature, block, deletability or radius changes.

import Konva from 'konva'
import { GLYPH_BOX, GLYPH_STROKE_WIDTH, LOCK_PATH, WHEELCHAIR_PATH } from './feature_glyphs'
import { OVERFLOW, REMOVABLE, WHEELCHAIR_FEATURES } from './seats'

const GLYPH_COLOR = 'white'
const GLYPH_EDGE_COLOR = '#111'
const GLYPH_EDGE_EXTRA = 1.6 // glyph units the dark edge adds to the white stroke
const OVERFLOW_EDGE_SCALE = 0.12 // "O" edge width / seat radius
export const LOCK_FILL_COLOR = '#111'
export const LOCK_EDGE_COLOR = 'white'
export const LOCK_EDGE_WIDTH = 2 // glyph units
const LOCK_SCALE = 0.55 // lock width / seat radius
// Lock centre, in seat radii from the seat centre: inside the circle at upper
// right (clear of the wheelchair glyph, which leaves that corner empty), or
// across the edge for overflow seats, whose "O" fills the middle.
const LOCK_INSIDE = 0.44
const LOCK_ON_EDGE = 0.8
const LABEL_COLOR = '#222'
const RING_COLOR = '#222'
const RING_DASH = [3, 2]
const RING_SCALE = 1.35 // dashed ring radius / seat radius
const GLYPH_SCALE = 1.4 // glyph width / seat radius
const OVERFLOW_FONT_SCALE = 1.3 // "O" font size / seat radius
const BLOCK_FONT_SCALE = 0.9 // block code font size / seat radius
const MIN_BLOCK_FONT = 6
const BLOCK_GAP = 1 // map units between the circle and the block code
const BLOCK_LABEL_WIDTH = 40 // wide enough for 4 characters, centred on the seat

export function createDecorations(layer) {
  return { layer, byKey: new Map() }
}

// Call for every seat on each render; node is the seat's Konva.Circle.
export function syncDecoration(decorations, key, seat, node) {
  const radius = node.radius()
  const locked = !seat.deletable
  const signature = seat.feature || seat.block_code || locked ? `${seat.feature}|${seat.block_code}|${locked}|${radius}` : null
  const current = decorations.byKey.get(key)
  if (current && current.signature === signature) return

  removeDecoration(decorations, key)
  if (!signature) return

  const group = new Konva.Group({ x: node.x(), y: node.y(), listening: false })
  buildShapes(seat, radius).forEach((shape) => group.add(shape))
  decorations.layer.add(group)
  node.on('xChange.decoration yChange.decoration', () => {
    group.position(node.position())
    decorations.layer.batchDraw()
  })
  decorations.byKey.set(key, { group, node, signature })
}

export function removeDecoration(decorations, key) {
  const current = decorations.byKey.get(key)
  if (!current) return
  current.node.off('.decoration')
  current.group.destroy()
  decorations.byKey.delete(key)
}

function buildShapes(seat, radius) {
  const shapes = []
  if (WHEELCHAIR_FEATURES.includes(seat.feature)) shapes.push(...wheelchairGlyph(radius))
  if (seat.feature === REMOVABLE) shapes.push(dashedRing(radius))
  if (seat.feature === OVERFLOW) shapes.push(overflowMark(radius))
  if (seat.block_code) shapes.push(blockLabel(seat.block_code, radius))
  if (!seat.deletable) shapes.push(lockBadge(radius, seat.feature === OVERFLOW ? LOCK_ON_EDGE : LOCK_INSIDE))
  return shapes
}

// A dark copy of the path, slightly wider, under the white one.
function wheelchairGlyph(radius) {
  return [
    wheelchairPath(radius, GLYPH_EDGE_COLOR, GLYPH_STROKE_WIDTH + GLYPH_EDGE_EXTRA),
    wheelchairPath(radius, GLYPH_COLOR, GLYPH_STROKE_WIDTH)
  ]
}

function wheelchairPath(radius, stroke, strokeWidth) {
  const scale = (radius * GLYPH_SCALE) / GLYPH_BOX
  return new Konva.Path({
    data: WHEELCHAIR_PATH,
    stroke,
    strokeWidth,
    lineCap: 'round',
    lineJoin: 'round',
    scale: { x: scale, y: scale },
    offset: { x: GLYPH_BOX / 2, y: GLYPH_BOX / 2 },
    listening: false
  })
}

// One filled path; `at` places its centre up and right of the seat centre.
function lockBadge(radius, at) {
  const scale = (radius * LOCK_SCALE) / GLYPH_BOX
  return new Konva.Path({
    data: LOCK_PATH,
    x: radius * at,
    y: -radius * at,
    fill: LOCK_FILL_COLOR,
    stroke: LOCK_EDGE_COLOR,
    strokeWidth: LOCK_EDGE_WIDTH,
    lineJoin: 'round',
    scale: { x: scale, y: scale },
    offset: { x: GLYPH_BOX / 2, y: GLYPH_BOX / 2 },
    listening: false
  })
}

function dashedRing(radius) {
  return new Konva.Circle({
    radius: radius * RING_SCALE,
    stroke: RING_COLOR,
    strokeWidth: 1,
    dash: RING_DASH,
    listening: false
  })
}

// White "O" with a dark edge stroked underneath it.
function overflowMark(radius) {
  const text = centredText('O', radius * OVERFLOW_FONT_SCALE, GLYPH_COLOR, radius * 2, { bold: true })
  text.setAttrs({ stroke: GLYPH_EDGE_COLOR, strokeWidth: radius * OVERFLOW_EDGE_SCALE, fillAfterStrokeEnabled: true })
  return text
}

function blockLabel(code, radius) {
  const fontSize = Math.max(MIN_BLOCK_FONT, radius * BLOCK_FONT_SCALE)
  const text = centredText(code, fontSize, LABEL_COLOR, fontSize, {})
  text.y(radius + BLOCK_GAP + fontSize / 2) // offset centres the text on y
  text.width(BLOCK_LABEL_WIDTH)
  text.offsetX(BLOCK_LABEL_WIDTH / 2)
  return text
}

// A text box of the given size centred on the group origin.
function centredText(value, fontSize, fill, size, { bold = false }) {
  return new Konva.Text({
    text: value,
    fontSize,
    fontStyle: bold ? 'bold' : 'normal',
    fill,
    width: size,
    height: size,
    align: 'center',
    verticalAlign: 'middle',
    offset: { x: size / 2, y: size / 2 },
    listening: false
  })
}

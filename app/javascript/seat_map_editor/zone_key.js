// Zone key under the editor toolbar: one entry per zone on the map (swatch,
// zone code, seat count) in zone order, then one entry for the lock badge.
// update() runs on every render; the DOM is rebuilt only when a zone, its
// colour or its seat count changes.

import { GLYPH_BOX, LOCK_PATH } from './feature_glyphs'
import { LOCK_EDGE_COLOR, LOCK_FILL_COLOR, LOCK_EDGE_WIDTH } from './seat_decorations'
import { withAlpha, zoneColor } from './zone_colors'

const SVG_NS = 'http://www.w3.org/2000/svg'
const SWATCH_ALPHA = 0.8 // matches the seat fill
const LOCK_TEXT = 'has tickets; cannot be deleted'

export function initZoneKey(element) {
  let signature = null

  function update(seats, progression) {
    if (!element) return
    const counts = new Map(progression.map((zone) => [zone, 0]))
    seats.forEach((seat) => {
      const zone = String(seat.zone)
      counts.set(zone, (counts.get(zone) || 0) + 1)
    })
    const entries = progression.map((zone) => ({ zone, count: counts.get(zone), color: zoneColor(zone, progression) }))
    const next = entries.map((e) => `${e.zone}:${e.count}:${e.color}`).join('|')
    if (next === signature) return
    signature = next
    element.replaceChildren(...entries.map(zoneItem), lockItem())
  }

  return { update }
}

function zoneItem({ zone, count, color }) {
  const swatch = document.createElement('span')
  swatch.className = 'zone-key__swatch'
  swatch.style.backgroundColor = withAlpha(color, SWATCH_ALPHA)
  return item(swatch, `${zone} (${count} ${count === 1 ? 'seat' : 'seats'})`, { zone })
}

function lockItem() {
  const svg = document.createElementNS(SVG_NS, 'svg')
  svg.setAttribute('class', 'zone-key__swatch zone-key__swatch--lock')
  svg.setAttribute('viewBox', `0 0 ${GLYPH_BOX} ${GLYPH_BOX}`)
  svg.setAttribute('aria-hidden', 'true')
  const path = document.createElementNS(SVG_NS, 'path')
  path.setAttribute('d', LOCK_PATH)
  path.setAttribute('fill', LOCK_FILL_COLOR)
  path.setAttribute('stroke', LOCK_EDGE_COLOR)
  path.setAttribute('stroke-width', LOCK_EDGE_WIDTH)
  path.setAttribute('stroke-linejoin', 'round')
  svg.appendChild(path)
  return item(svg, LOCK_TEXT, { lock: 'true' })
}

function item(swatch, text, data) {
  const li = document.createElement('li')
  li.className = 'zone-key__item'
  Object.assign(li.dataset, data)
  const label = document.createElement('span')
  label.className = 'zone-key__label'
  label.textContent = text
  li.append(swatch, label)
  return li
}

// The radius box: shows the common circle radius of the selection (the seat's
// width column, used as the SVG/canvas radius), or "mult." when the selection
// spans sizes. A typed radius is applied to every seat the box was showing
// when focus leaves the box (Enter applies at once, Escape cancels).

import * as SeatStore from './seats'
import { initSelectionField } from './selection_field'

const MIN_RADIUS = 2
const MAX_RADIUS = 99

export function initRadiusPanel(ctx, input) {
  initSelectionField(ctx, input, {
    valueOf: (seat) => seat.width,
    commit: (raw, keys) => {
      const radius = parseInt(raw, 10)
      if (Number.isNaN(radius) || radius < MIN_RADIUS || radius > MAX_RADIUS || String(radius) !== raw) {
        ctx.setStatus(`Radius must be a whole number between ${MIN_RADIUS} and ${MAX_RADIUS}`, 'error')
        return
      }
      SeatStore.setRadius(ctx.store, keys, radius)
      ctx.setStatus(`Radius ${radius} applied to ${keys.length} seat(s)`)
      ctx.onMutated()
    }
  })
}

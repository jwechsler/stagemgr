// The zone ID box: shows the common zone of the selection, or "mult." when
// the selection spans zones. A typed zone is applied to every seat the box
// was showing when focus leaves the box (Enter applies it at once, Escape
// cancels; see selection_field.js). Mirrors the server rule: 1-2 chars
// A-Z/0-9, never "*".

import * as SeatStore from './seats'
import { initSelectionField } from './selection_field'

export function initZonePanel(ctx, input) {
  initSelectionField(ctx, input, {
    valueOf: (seat) => seat.zone,
    commit: (raw, keys) => {
      const zone = raw.toUpperCase()
      if (!SeatStore.ZONE_FORMAT.test(zone)) {
        ctx.setStatus('Zone must be 1-2 characters A-Z or 0-9 ("*" is not allowed on seats)', 'error')
        return
      }
      SeatStore.setZone(ctx.store, keys, zone)
      ctx.setStatus(`Zone ${zone} applied to ${keys.length} seat(s)`)
      ctx.onMutated()
    }
  })
}

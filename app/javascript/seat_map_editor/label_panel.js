// The seat label box: editable only when exactly one seat is selected
// (labels are unique per map). Shows the seat's location; a new label is
// applied when focus leaves the box (Enter applies at once, Escape cancels)
// after a client-side uniqueness check (the server enforces uniqueness again
// on save).

import * as SeatStore from './seats'
import { initSelectionField } from './selection_field'

export function initLabelPanel(ctx, input) {
  initSelectionField(ctx, input, {
    singleOnly: true,
    valueOf: (seat) => seat.location,
    commit: (raw, keys) => {
      const key = keys[0]
      const label = raw.toUpperCase()
      if (!label) {
        ctx.setStatus('Label cannot be blank', 'error')
        return
      }
      if (SeatStore.locationTaken(ctx.store, label, key)) {
        ctx.setStatus(`Label ${label} is already used on this map`, 'error')
        return
      }
      SeatStore.setLocation(ctx.store, key, label)
      ctx.setStatus(`Seat relabeled to ${label}`)
      ctx.onMutated()
    }
  })
}

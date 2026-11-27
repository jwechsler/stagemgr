// The Feature select: shows the common feature of the selection ("none" when
// it has none), or "mult." when the selection mixes features. Picking a choice
// stamps it onto every selected seat. The allowed features are the select's
// own option values, rendered from Seat::FEATURES, so the list is not repeated
// here.

import * as SeatStore from './seats'
import { initSelectionField, MULTIPLE } from './selection_field'

export function featureOptions(select) {
  return Array.from(select.options).map((o) => o.value).filter((v) => v !== '' && v !== MULTIPLE)
}

export function initFeaturePanel(ctx, select) {
  const allowed = featureOptions(select)
  initSelectionField(ctx, select, {
    valueOf: (seat) => seat.feature || '',
    commit: (raw) => {
      const error = SeatStore.setFeature(ctx.store, Array.from(ctx.selection), raw, allowed)
      if (error) {
        ctx.setStatus(error, 'error')
        return
      }
      ctx.setStatus(`Feature ${raw || 'none'} applied to ${ctx.selection.size} seat(s)`)
      ctx.onMutated()
    }
  })
}

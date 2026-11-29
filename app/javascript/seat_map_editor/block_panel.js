// The Block box: shows the common block code of the selection, or "mult." when
// the selection spans blocks. A typed code is stamped onto every seat the box
// was showing when focus leaves the box (Enter applies at once, Escape
// cancels); emptying the box and leaving it clears the block. Mirrors the server rule: 1-4
// chars A-Z/0-9, upcased.

import * as SeatStore from './seats'
import { initSelectionField } from './selection_field'

export function initBlockPanel(ctx, input) {
  initSelectionField(ctx, input, {
    allowBlank: true,
    valueOf: (seat) => seat.block_code || '',
    commit: (raw, keys) => {
      const error = SeatStore.setBlock(ctx.store, keys, raw)
      if (error) {
        ctx.setStatus(error, 'error')
        return
      }
      const code = raw.toUpperCase()
      ctx.setStatus(code ? `Block ${code} applied to ${keys.length} seat(s)` : `Block cleared on ${keys.length} seat(s)`)
      ctx.onMutated()
    }
  })
}

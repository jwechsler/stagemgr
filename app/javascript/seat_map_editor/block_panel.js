// The Block box: shows the common block code of the selection, or "mult." when
// the selection spans blocks. Enter or Tab stamps the typed code onto every
// selected seat; an empty box clears the block. Mirrors the server rule: 1-4
// chars A-Z/0-9, upcased.

import * as SeatStore from './seats'
import { initSelectionField } from './selection_field'

export function initBlockPanel(ctx, input) {
  initSelectionField(ctx, input, {
    allowBlank: true,
    valueOf: (seat) => seat.block_code || '',
    commit: (raw) => {
      const error = SeatStore.setBlock(ctx.store, Array.from(ctx.selection), raw)
      if (error) {
        ctx.setStatus(error, 'error')
        return
      }
      const code = raw.toUpperCase()
      ctx.setStatus(code ? `Block ${code} applied to ${ctx.selection.size} seat(s)` : `Block cleared on ${ctx.selection.size} seat(s)`)
      ctx.onMutated()
    }
  })
}

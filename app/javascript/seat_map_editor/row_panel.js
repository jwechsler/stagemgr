// The row box: shows the common row of the selection, or "mult." when the
// selection spans rows. A typed row is stamped onto every seat the box was
// showing when focus leaves the box (marquee a row, retype it; Enter applies
// at once, Escape cancels). Case is kept as typed, like the New Seat
// form. The label (location) is a separate field and is not rewritten.

import * as SeatStore from './seats'
import { initSelectionField } from './selection_field'

const MAX_ROW_LENGTH = 4

export function initRowPanel(ctx, input) {
  initSelectionField(ctx, input, {
    valueOf: (seat) => seat.row,
    commit: (row, keys) => {
      if (row.length > MAX_ROW_LENGTH) {
        ctx.setStatus(`Row must be 1-${MAX_ROW_LENGTH} characters`, 'error')
        return
      }
      SeatStore.setRow(ctx.store, keys, row)
      ctx.setStatus(`Row ${row} applied to ${keys.length} seat(s)`)
      ctx.onMutated()
    }
  })
}

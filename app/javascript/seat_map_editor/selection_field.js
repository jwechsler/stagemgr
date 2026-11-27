// Shared behavior for the selection-scoped fields in the editor toolbar
// (Row, Number, Label, Zone, Feature, Block, Radius, X, Y): the field shows the
// selection's common value, or "mult." when the selection spans multiple
// values. A text box commits on Enter or Tab (Escape reverts it); a <select>
// commits as soon as a choice is picked. Either way the value is stamped onto
// every selected seat.
export const MULTIPLE = 'mult.'

// singleOnly: the field only accepts input when exactly one seat is selected
// (used for per-seat-unique values like the label); a larger selection shows
// "mult." grayed out.
// allowBlank: an empty text box commits '' (clearing the value) instead of
// being ignored. A select always commits its blank ("none") choice.
// A select must carry a disabled option whose value is MULTIPLE.
export function initSelectionField(ctx, input, { valueOf, commit, singleOnly = false, allowBlank = false }) {
  function refresh() {
    const keys = Array.from(ctx.selection)
    if (keys.length === 0 || (singleOnly && keys.length > 1)) {
      input.value = keys.length > 1 ? MULTIPLE : ''
      input.disabled = true
      return
    }
    input.disabled = false
    const values = new Set(
      keys.map((k) => ctx.store.seats.get(k)).filter(Boolean).map((seat) => String(valueOf(seat)))
    )
    input.value = values.size === 1 ? values.values().next().value : MULTIPLE
  }

  if (input.tagName === 'SELECT') {
    input.addEventListener('change', () => {
      if (input.value !== MULTIPLE) commit(input.value)
      refresh()
      input.blur() // hand the keyboard back to the canvas shortcuts
    })
  } else {
    input.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' || e.key === 'Tab') {
        e.preventDefault()
        const raw = input.value.trim()
        if ((raw !== '' || allowBlank) && raw.toLowerCase() !== MULTIPLE) commit(raw)
        refresh()
        input.blur()
      } else if (e.key === 'Escape') {
        refresh()
        input.blur()
      }
    })
  }

  ctx.onSelectionChanged.push(refresh)
  refresh()
}

// Shared behavior for the selection-scoped fields in the editor toolbar
// (Row, Number, Label, Zone, Feature, Block, Radius, X, Y): the field shows the
// selection's common value, or "mult." when the selection spans multiple
// values.
//
// A text box applies a typed value when focus leaves it by any means
// (clicking a seat, the background, a button or another box) and at once on
// Enter or Tab; Escape reverts the box without applying anything. A <select>
// applies a choice as soon as it is picked.
//
// The value is stamped onto the seats the box was showing while the user
// typed (its bound keys), never onto whatever the click that took focus away
// selects: the editor flushes pending edits before it changes the selection,
// and refresh() flushes too before it rebinds the box. A box the user has not
// edited never commits, so clicking in and out (or past "mult.") is a no-op.
export const MULTIPLE = 'mult.'

// singleOnly: the field only accepts input when exactly one seat is selected
// (used for per-seat-unique values like the label); a larger selection shows
// "mult." grayed out.
// allowBlank: an empty text box commits '' (clearing the value) instead of
// being ignored. A select always commits its blank ("none") choice.
// A select must carry a disabled option whose value is MULTIPLE.
// commit(raw, keys) applies raw to the given seat keys.
export function initSelectionField(ctx, input, { valueOf, commit, singleOnly = false, allowBlank = false }) {
  let boundKeys = [] // the seats the displayed value describes
  let rendered = '' // the value refresh() last put in the box

  const isSelect = input.tagName === 'SELECT'
  const isDirty = () => !input.disabled && input.value !== rendered
  // A select's blank option is a real choice ("none"); a blank text box is
  // ignored unless the field allows clearing.
  const isCommittable = (raw) => (raw !== '' || allowBlank || isSelect) && raw.toLowerCase() !== MULTIPLE

  // Commit a pending edit to the bound keys, at most once: the box is marked
  // clean before commit runs, so the re-render commit triggers (and any blur
  // that follows) finds nothing to do.
  function flush() {
    if (!isDirty()) return
    const raw = input.value.trim()
    const keys = boundKeys
    rendered = input.value
    if (isCommittable(raw)) commit(raw, keys)
  }

  function refresh() {
    flush()
    const keys = Array.from(ctx.selection)
    boundKeys = keys
    if (keys.length === 0 || (singleOnly && keys.length > 1)) {
      input.value = keys.length > 1 ? MULTIPLE : ''
      input.disabled = true
    } else {
      input.disabled = false
      const values = new Set(
        keys.map((k) => ctx.store.seats.get(k)).filter(Boolean).map((seat) => String(valueOf(seat)))
      )
      input.value = values.size === 1 ? values.values().next().value : MULTIPLE
    }
    rendered = input.value
  }

  // Revert the box and let the editor recompute its buttons.
  function settle() {
    refresh()
    ctx.onFieldEdited(false)
  }

  if (isSelect) {
    input.addEventListener('change', () => {
      flush()
      settle()
      input.blur() // hand the keyboard back to the canvas shortcuts
    })
  } else {
    // Commit (or discard) here rather than relying on blur alone: a page
    // without window focus may not fire blur. The blur that follows finds
    // the box clean.
    const leave = () => {
      flush()
      settle()
    }
    input.addEventListener('input', () => ctx.onFieldEdited(isDirty()))
    input.addEventListener('keydown', (e) => {
      if (e.isComposing) return // an IME owns these keys; blur still commits
      if (e.key === 'Enter' || e.key === 'Tab') {
        e.preventDefault()
        leave()
        input.blur()
      } else if (e.key === 'Escape') {
        rendered = input.value // discard: nothing left to commit
        leave()
        input.blur()
      }
    })
    input.addEventListener('blur', leave)
  }

  ctx.pendingEdits.push(flush)
  ctx.onSelectionChanged.push(refresh)
  refresh()
}

// Cmd-click (macOS) or Ctrl-click (Windows, Linux) on the map background adds
// a seat centred on the click point, at the map's standard radius, with row,
// number, label and zone suggested from the nearest seat. The new seat becomes
// the selection, so the toolbar boxes edit its details.
//
// selection.js decides what counts as a click (no marquee movement past its
// drag threshold, on the background rather than a seat) and hands the click
// here; a modified click on a seat stays an ordinary seat click.

import * as SeatStore from './seats'
import { MAX_COORDINATE } from './coordinate_panel'

const PRIMARY_BUTTON = 0

export function initAddSeat(ctx) {
  // macOS turns Ctrl-click into a secondary click: the browser fires
  // contextmenu between mousedown and mouseup. That click opens the menu (not
  // blocked here) and never adds a seat.
  let contextMenuOpened = false
  ctx.stage.on('mousedown', () => {
    contextMenuOpened = false
  })
  ctx.stage.on('contextmenu', () => {
    contextMenuOpened = true
  })

  function isAddGesture(evt) {
    return evt.button === PRIMARY_BUTTON && (evt.metaKey || evt.ctrlKey) && !contextMenuOpened
  }

  function addSeatAt(point) {
    ctx.flushPendingEdits() // a typed toolbar value lands first, as its own undo step
    const x = Math.round(point.x)
    const y = Math.round(point.y)
    if (x < 0 || y < 0 || x > MAX_COORDINATE || y > MAX_COORDINATE) {
      ctx.setStatus('Click inside the map to add a seat', 'error')
      return
    }
    const radius = SeatStore.standardRadius(ctx.store)
    const seat = SeatStore.addSeat(ctx.store, {
      ...SeatStore.suggestNewSeat(ctx.store, x, y),
      origin_x: x,
      origin_y: y,
      width: radius,
      height: radius
    })
    ctx.onMutated()
    ctx.setSelection([seat.key])
    ctx.setStatus(`Added seat ${seat.location}. Edit its details in the toolbar.`)
  }

  // Returns true when evt was the add-seat gesture (whether or not a seat could
  // be placed there), so the caller skips its own click handling.
  ctx.addSeatOnClick = (evt, point) => {
    if (!isAddGesture(evt)) return false
    addSeatAt(point)
    return true
  }
}

// In-memory working copy of the seat map. Every mutation funnels through
// here so the single-level undo snapshot can never desync from the canvas.
// Keys: String(seat.id) for persisted seats, "new-N" for unsaved additions.

export const ZONE_FORMAT = /^[A-Z0-9]{1,2}$/
// Mirrors Seat::BLOCK_CODE_FORMAT.
export const BLOCK_CODE_FORMAT = /^[A-Z0-9]{1,4}$/
// Feature names the editor gives meaning to (drawing, the overflow-needs-a-
// block rule); keep in sync with Seat::REMOVABLE, ::OVERFLOW and
// ::WHEELCHAIR_FEATURES. The list of allowed features itself is read from the
// page (rendered from Seat::FEATURES), not repeated here.
export const REMOVABLE = 'removable'
export const OVERFLOW = 'overflow'
export const WHEELCHAIR_FEATURES = ['wheelchair', REMOVABLE]
// Circle radius for a seat with no width, and for a seat added to an empty map.
export const DEFAULT_RADIUS = 8

export function createStore(seatRows) {
  const seats = new Map()
  seatRows.forEach((s) => seats.set(String(s.id), { ...s, key: String(s.id) }))
  return {
    seats,
    original: new Map(Array.from(seats, ([k, v]) => [k, { ...v }])),
    deleted: new Set(), // keys of persisted seats removed in this session
    newCounter: 0,
    undoSnapshot: null // single level: the state before the last mutation
  }
}

function snapshot(store) {
  return {
    seats: new Map(Array.from(store.seats, ([k, v]) => [k, { ...v }])),
    deleted: new Set(store.deleted)
  }
}

// Call once at the START of any discrete mutation (drag, add, delete,
// zone stamp). Ctrl+Z restores exactly this state.
export function beginMutation(store) {
  store.undoSnapshot = snapshot(store)
}

export function undo(store) {
  if (!store.undoSnapshot) return false
  store.seats = store.undoSnapshot.seats
  store.deleted = store.undoSnapshot.deleted
  store.undoSnapshot = null
  return true
}

export function canUndo(store) {
  return store.undoSnapshot !== null
}

export function addSeat(store, attrs) {
  beginMutation(store)
  const key = `new-${++store.newCounter}`
  const seat = { id: null, key, zone: 'A', feature: null, block_code: null, deletable: true, ...attrs }
  store.seats.set(key, seat)
  return seat
}

// Returns {blocked: [seat, ...]} without mutating when any selected seat has
// sold/held tickets — deletion is all-or-nothing like the server batch.
export function deleteSeats(store, keys) {
  const blocked = keys
    .map((k) => store.seats.get(k))
    .filter((s) => s && !s.deletable)
  if (blocked.length) return { blocked }

  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (!seat) return
    store.seats.delete(k)
    if (seat.id) store.deleted.add(k)
  })
  return { blocked: [] }
}

export function setZone(store, keys, zone) {
  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) seat.zone = zone
  })
}

// Blank -> null; otherwise the feature if allowed (Seat::FEATURES, read from
// the page by the caller), or undefined when it is not.
export function normalizeFeature(raw, allowedFeatures) {
  const feature = String(raw ?? '').trim().toLowerCase()
  if (feature === '') return null
  return allowedFeatures.includes(feature) ? feature : undefined
}

// Blank -> null; otherwise the upcased code if valid, or undefined.
export function normalizeBlockCode(raw) {
  const code = String(raw ?? '').trim().toUpperCase()
  if (code === '') return null
  return BLOCK_CODE_FORMAT.test(code) ? code : undefined
}

// Returns an error message without mutating when the stamp would break the
// model's rules (unknown feature, or an overflow seat without a block), else
// stamps every seat and returns null.
export function setFeature(store, keys, raw, allowedFeatures) {
  const feature = normalizeFeature(raw, allowedFeatures)
  if (feature === undefined) return `Feature must be one of ${allowedFeatures.join(', ')} (or none)`
  if (feature === OVERFLOW && keys.some((k) => !store.seats.get(k)?.block_code)) {
    return 'Give the seat(s) a block before marking them overflow'
  }

  if (keys.every((k) => (store.seats.get(k)?.feature ?? null) === feature)) return null // keep the undo step

  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) seat.feature = feature
  })
  return null
}

// As setFeature: an error message without mutating, or null once stamped.
// A blank value clears the block (not allowed on an overflow seat).
export function setBlock(store, keys, raw) {
  const blockCode = normalizeBlockCode(raw)
  if (blockCode === undefined) return 'Block must be 1-4 characters A-Z or 0-9'
  if (blockCode === null && keys.some((k) => store.seats.get(k)?.feature === OVERFLOW)) {
    return 'An overflow seat needs a block; change its feature first'
  }

  if (keys.every((k) => (store.seats.get(k)?.block_code ?? null) === blockCode)) return null // keep the undo step

  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) seat.block_code = blockCode
  })
  return null
}

// The seat's width column is used as the circle radius everywhere it renders;
// height is legacy/unused for circles and left untouched.
export function setRadius(store, keys, radius) {
  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) seat.width = radius
  })
}

// Relabel a single seat. Uniqueness is checked by the caller (and enforced
// again server-side on save).
export function setLocation(store, key, location) {
  const seat = store.seats.get(key)
  if (!seat) return

  beginMutation(store)
  store.seats.get(key).location = location
}

// Row and seat number are independent of the label: changing them never
// rewrites location (and relabelling never touches them).
export function setRow(store, keys, row) {
  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) seat.row = row
  })
}

// number must already be a Number (matches the loaded JSON integer, so
// computeOps' !== diff sees an unchanged value as unchanged).
export function setSeatNumber(store, key, number) {
  const seat = store.seats.get(key)
  if (!seat) return

  beginMutation(store)
  store.seats.get(key).seat_number = number
}

// Stamp one axis onto every selected seat (alignment). field is whitelisted
// so a caller can never write arbitrary attributes through this path.
export function setCoordinate(store, keys, field, value) {
  if (field !== 'origin_x' && field !== 'origin_y') return

  beginMutation(store)
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) seat[field] = value
  })
}

// Positions are written on drag end (the drag start took the undo snapshot).
export function setPositions(store, positions) {
  positions.forEach(({ key, x, y }) => {
    const seat = store.seats.get(key)
    if (!seat) return
    seat.origin_x = Math.round(x)
    seat.origin_y = Math.round(y)
  })
}

export function zonesOf(store, keys) {
  const zones = new Set()
  keys.forEach((k) => {
    const seat = store.seats.get(k)
    if (seat) zones.add(seat.zone)
  })
  return zones
}

// Build a label in the style of an existing one: the last run of digits in
// `pattern` is replaced by `number`, zero-padded to at least that run's length
// (never truncated). labelLike('A-01', 9, 'A') => 'A-09';
// labelLike('C-A12B', 100, 'C') => 'C-A100B'. A pattern with no digits (or no
// pattern) falls back to row + number.
export function labelLike(pattern, number, row) {
  const runs = pattern ? [...String(pattern).matchAll(/\d+/g)] : []
  if (runs.length === 0) return `${row}${number}`
  const last = runs[runs.length - 1]
  const padded = String(number).padStart(last[0].length, '0')
  return pattern.slice(0, last.index) + padded + pattern.slice(last.index + last[0].length)
}

// Suggest properties for a seat added at (x, y): row and zone from the nearest
// seat, the next seat number in that row, and a location in the label style of
// the nearest seat. The number advances past any location already on the map
// (unsaved new seats included; seats deleted in this session are not, as with
// locationTaken), so the location is free and still matches the number.
export function suggestNewSeat(store, x, y) {
  let nearest = null
  let nearestDist = Infinity
  store.seats.forEach((s) => {
    const d = (s.origin_x - x) ** 2 + (s.origin_y - y) ** 2
    if (d < nearestDist) {
      nearestDist = d
      nearest = s
    }
  })

  const row = nearest ? nearest.row : 'A'
  let maxNumber = 0
  store.seats.forEach((s) => {
    if (s.row === row && s.seat_number > maxNumber) maxNumber = s.seat_number
  })

  let seatNumber = maxNumber + 1
  const pattern = nearest ? nearest.location : null
  while (locationTaken(store, labelLike(pattern, seatNumber, row))) seatNumber += 1

  return {
    row,
    seat_number: seatNumber,
    location: labelLike(pattern, seatNumber, row),
    zone: nearest ? nearest.zone : 'A'
  }
}

// The map's standard seat radius: the most common width (ties go to the
// larger), or DEFAULT_RADIUS on a map with no seats.
export function standardRadius(store) {
  const counts = new Map()
  store.seats.forEach((s) => {
    if (s.width > 0) counts.set(s.width, (counts.get(s.width) || 0) + 1)
  })
  let radius = DEFAULT_RADIUS
  let radiusCount = 0
  counts.forEach((count, width) => {
    if (count > radiusCount || (count === radiusCount && width > radius)) {
      radius = width
      radiusCount = count
    }
  })
  return radius
}

const UPDATE_FIELDS = [
  'origin_x', 'origin_y', 'width', 'height', 'zone', 'location', 'row', 'seat_number', 'feature', 'block_code'
]

// Diff the working copy against the loaded state -> bulk_update_seats ops.
export function computeOps(store) {
  const ops = []
  store.deleted.forEach((k) => ops.push({ op: 'delete', id: Number(k) }))
  store.seats.forEach((s, k) => {
    if (!s.id) {
      ops.push({
        op: 'create',
        client_id: k,
        location: s.location,
        row: s.row,
        seat_number: s.seat_number,
        origin_x: s.origin_x,
        origin_y: s.origin_y,
        width: s.width,
        height: s.height,
        zone: s.zone,
        // Always sent, null when unset: the server clears these on null.
        feature: s.feature ?? null,
        block_code: s.block_code ?? null
      })
    } else {
      const before = store.original.get(k)
      const changed = {}
      // A cleared feature or block goes out as an explicit null, which the
      // server treats as "clear" for those two attributes only.
      UPDATE_FIELDS.forEach((f) => {
        if (s[f] !== before[f]) changed[f] = s[f] ?? null
      })
      if (Object.keys(changed).length) ops.push({ op: 'update', id: s.id, ...changed })
    }
  })
  return ops
}

export function isDirty(store) {
  return computeOps(store).length > 0
}

export function locationTaken(store, location, excludeKey = null) {
  let taken = false
  store.seats.forEach((s, k) => {
    if (k !== excludeKey && s.location === location) taken = true
  })
  return taken
}

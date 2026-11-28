# Plan: seat features, wheelchair blocks and clearer seat maps

On approval, step one is to copy this file to `plan-seat-features.md` in the
stagemgr root (repo convention). One local branch off `release/2026-11e`, a
commit per phase, manual acceptance on dev (Safari included) before the single PR.

## Context

Seat maps do not show what the seat data knows. Wheelchair positions are drawn
into each base image by hand, zones show only as a thin coloured border, and a
sold seat is an opaque dark grey disc. `seats.feature` is free text set only by
CSV import (`Accessible`, `Wheelchair accessible`, `wheelchair` in dev) and
nothing draws it. The goal: a fixed set of seat features drawn from data, zone
colour as the fill, a quieter sold marker, and no more editing the base image
for wheelchair seating.

Found while exploring, and fixed here:

- The "remain in my wheelchair" checkbox has been invisible since 2019
  (`#accessible.hide` beats jQuery `.show()`), so `seat_assignments.accessibility`
  has never been saved and the reserved-seating wheelchair alert never fires.
- `order_mailer/_seating_information.html.haml:6` sorts feature values that
  include nil, which raises on an order mixing a feature seat with an ordinary
  one (250 such orders in dev). **Not yet confirmed by rendering one; phase 1
  starts by reproducing it. If it is real it may deserve its own hotfix.**
- The editor loads `feature` but cannot edit it.

## Decisions (settled with Jeremy 2026-11-26)

1. Features are a fixed set: `wheelchair`, `removable`, `overflow`, or none.
2. `wheelchair` and `removable` show the same wheelchair icon to patrons; the
   difference is visible to staff only (admin maps and the editor).
3. Overflow is automatic. Seats sharing a **block code** on a map form a block.
   While any wheelchair/removable seat in a block is booked with a wheelchair,
   every overflow seat in that block is held.
   (Superseded 2026-11-27, decision 2 below: each overflow seat gives up
   one seat of the block; only "remain in my wheelchair" puts it in use.)
4. Overflow seats start on sale. The hold is applied when the wheelchair order
   is **completed** (Processed or Hold), not while it is in a cart.
5. If the overflow seat is already sold or in a cart, the wheelchair booking
   still goes through and the box-office alert names the seat to reseat.
   (Superseded 2026-11-27, decision 8 below: another seat of the block is
   held instead; the alert only when the block has no free seat.)
6. The wheelchair checkbox at booking is fixed and kept.
   (Superseded 2026-11-27, decision 7 below: a three-way choice.)
7. Staff can switch "wheelchair in use" on or off per seat on an existing order.
   (Superseded 2026-11-27, decision 7 below: three states, Remains in
   chair / Transfers / Not in use.)
8. The switch is for theater users, box office and admin: everyone who can
   update a ticket order (confirmed 2026-11-26). It is not limited by theater,
   as Update seating is not.

## Proposed, not yet discussed (object at approval)

- **Existing data:** all three current feature spellings become `wheelchair`.
  Removable and overflow seats, and block codes, are then tagged in the editor.
- **Counts:** an auto-held overflow seat comes off "seats left" and counts as
  Held in house counts, so Sellable stays true.
- **Change Seating:** a wheelchair flag follows the ticket to its new seat when
  that seat is wheelchair/removable, and is dropped otherwise.
- **Confirmation email:** stops printing the raw feature word; says
  "A wheelchair space is set for A-06." only when one was requested.
- **Legend** under each live map (zone swatches labelled by zone code).
- **Known gap:** an overflow seat sitting in someone's cart when the wheelchair
  order completes, and then bought, produces a conflict that the alert email
  (already sent) does not name. Staff see it on the admin map. Accepted for now.
  (Superseded 2026-11-27, decision 8 below: a substitute seat is held.)
- **Order vs `plan-seat-label-format.md`:** this goes first. That plan then adds
  Section beside the new Feature and Block controls and reworks the same import
  and `bulk_update_seats` code.

## Mockup

Theater Two (map 3), row A. Example tagging: A-06, A-07 `wheelchair`, A-08
`removable`, A-09 `overflow`, all block `W1`. Zone A orange, zone B purple.

```
PUBLIC, nothing sold                      legend
 A-02 A-03 A-04 A-05 A-06 A-07 A-08 A-09   (█) Zone A   (▓) Zone B
 (█)  (█)  (█)  (█)  (♿)  (♿)  (♿)  (█)    (●) Your seats   (×) Taken
  zone-colour fill; wheelchair icon on    (♿) Wheelchair accessible
  the zone fill; removable looks the same

PUBLIC, A-03 sold, A-06 booked with a wheelchair, you hold A-04
 (█)  (×)  (●)  (█)  (×)  (♿)  (♿)  (×)
       │    │         │              └ overflow, held automatically
       │    └ green, as today        (patrons just see "taken")
       └ pale grey disc, thin grey ring, small ×

ADMIN, same moment
 (█)  (×)  (●)  (█)  [♿]  (♿)  (♿┄) (×┄)
                      │          │     └ dashed ring = overflow, held
                      │          └ dashed ring = removable
                      └ sold with wheelchair in use: plain taken seat (decision 9)
 hover: "A-09 · overflow · block W1 · held for wheelchair at A-06"

ADMIN ORDER PAGE, Tickets box
 Reserved Seating: A-06, A-07          [Update seating]
 Wheelchair in use:  A-06 [on]   A-07 [off]

EDITOR toolbar
 Row [A] Number [6] Label [A-06] Zone [A] Feature [wheelchair ▾] Block [W1] Radius [12] X Y
```

Not zoned (`present_as_zoned` off): available seats keep today's blue fill.

## Design

**Data**
- `seats.feature` stays a string, validated to the three values or nil;
  `Seat::FEATURES` constants, `accessible?` = wheelchair or removable,
  `overflow?`. Migration normalises existing values.
- New `seats.block_code` (string, nullable, 1–4 chars A–Z/0–9, upcased like
  zone). Required on an overflow seat; a block with an overflow seat but no
  wheelchair/removable seat is a validation error naming the block.
- `seat_assignments.accessibility` keeps its one value, `wheelchair`.
- A held overflow seat is the existing, never-used `SeatAssignment::BROKEN`
  (`N/A`) status. `charge_after_checks.rb` and `ticket_revenue_analysis.rb`
  already treat it correctly.

**`OverflowHold`** (new PORO in `app/models`, beside `SeatRelease` / `SeatReseat`)
- `OverflowHold.sync(performance_id)` recomputes every block, idempotently,
  under a row lock: block in use (an Assigned wheelchair/removable seat with
  `accessibility` set) → its Available overflow seats become N/A; not in use →
  its N/A overflow seats become Available. Returns overflow seats it could not
  hold (sold or in a cart). Returns at once for a map with no overflow seats.
- Called from every point where an assignment's status or accessibility
  changes: `SeatAssignment.assign_seats_to_saved_order`, `reseating_commit`,
  `unassign_from_order`, `release_seat_assignments`, `SeatRelease#apply!`,
  `Orders::TicketOrderAddition`, and the new staff switch. A recompute rather
  than per-event bookkeeping, so no path can leave a stale hold.

**Drawing** (all live maps are already SVG circles over the base image)
- One shared partial for a seat, replacing the duplicated markup in
  `admin/ticket_orders/_seatmap.html.haml` and
  `seat_assignments/_available_seatmap.html.haml`. The `<circle class="seat
  STATE" data-…>` is unchanged, so `seat_assignment.js`, `reseating.js` and the
  Cucumber selectors keep working. After it, non-clickable siblings: an `×` and,
  on wheelchair/removable seats, `<use>` of one wheelchair `<symbol>` defined
  once per map (own-drawn path, scaled to the seat radius).
- State stays class-driven because the scripts flip classes in the browser:
  CSS shows the `×` only beside `.seat.unavailable` and hides the icon there.
- Zone colour becomes a CSS variable on the circle (`--zone-fill`), used by
  `.seat.available { fill: var(--zone-fill, #0000FF) }`; the inline stroke goes.
  `ZoneHelper#zone_stroke_style` becomes `zone_fill_style` (palette unchanged,
  `zone_colors.js` kept in sync).
- New `.seat.unavailable` rule (pale fill, thin grey ring); dead `.held` / `.na`
  rules removed. Rules go in both `application.scss` and `frontend.css`; the
  staff-only markers (`seat--removable`, `seat--overflow`,
  hover `<title>`) are styled in `application.scss`
  only, so the public page never shows them.
- `SeatMapDecorator#preview` uses the same fill. Heatmap and the unlinked PNG
  quickview are left alone.

**Booking**
- `_ticket_class_selector.html.haml` / `seat_assignment.js`: toggle the `hide`
  class instead of `.show()`, reset the checkbox each time the dialog opens.
- `wheelchair_conversion_alert` adds a line per overflow seat that could not be
  held: seat, order number, "reseat this patron".
- Staff switch: the dead `admin/ticket_orders/_wheelchair_conversions.html.haml`
  is revived as the switches, rendered in `admin/ticket_line_items/_table.html.haml`;
  one new admin member route, same permission as Change Seating; a conflict
  comes back as a warning naming the sold overflow seat.

**Editor and import**
- Feature select and Block box built on `selection_field.js` like
  `zone_panel.js`; `SeatStore.setFeature` / `setBlock`; `computeOps` sends both;
  `Admin::SeatMapsController` permits `block_code` and lets `feature` be
  cleared (today `.compact` drops nil). Seats draw the icon (dashed ring for
  removable) or an "O", plus the block code.
- `SeatGeometryImport`: `feature` validated (case-insensitive), optional `block`
  column; a bad value skips the row and is reported like other bad rows.

## Phases (coder then tester for each, per CLAUDE.md)

1. Reproduce the email failure; migration, `Seat` rules, import, email wording.
2. Editor: Feature and Block.
3. Drawing: shared partial, symbol, CSS, zone fill, legend, preview.
4. Wheelchair checkbox and alert email.
5. `OverflowHold`, its call sites, seats-left and house-count treatment.
6. Staff switch on the order page and staff-only map markers.
7. Docs (`setup/seat-maps.md`, `setup/seat-map-editor.md`,
   `ticketing/seat-selection.md`, `ticketing/creating-ticket-order-rs.md`,
   `productions/general-vs-reserved.md`) with new screenshots; release notes.

## Verification

- RSpec per phase: `seat_spec`, `seat_geometry_import_spec`, new
  `overflow_hold_spec` (hold, release on refund / reseat / switch off, conflict
  returned, concurrent completion), `zone_helper_spec`, seat map controller
  specs, mailer specs for both emails, house count spec.
- Cucumber: existing seating features unchanged and green; new scenarios for
  the checkbox appearing on a wheelchair seat, a completed wheelchair order
  holding the block's overflow seat, refund releasing it, and the staff switch.
  Delete `public/assets` first for `@javascript`.
- `bundle exec rubocop` and `bin/haml-lint` on changed files.
- On dev: tag Theater Two row A as in the mockup, turn on a second zone and
  `present_as_zoned`, then walk the public flow, admin order entry, Change
  Seating and the order-page switch in Safari and Chrome; confirm the alert
  email in the Postmark sandbox and the house count after the hold.

## Base images (added 2026-11-26)

Five base images had wheelchair pictograms printed on them, with the
wheelchair seats drawn as small circles underneath (maps 1, 3, 4, 5, 6). The
pictograms are removed and those seats now take their map's standard radius,
lined up with their rows. Applied on dev. Production needs the same at the
deploy of this feature: on each seat map's edit page, upload the edited image
and its geometry CSV from `~/dev/wit/seat-map-refresh/` (`edited/`,
`geometry/`; originals in `original/`). Not earlier: the CSVs carry the `block`
column and the `wheelchair` feature value.

## Editor zone fills (added 2026-11-26)

The seat map editor always fills unselected seats with their zone's colour,
whatever "Present as zoned" is set to: zones affect pricing even when the
public presentation is off (Jeremy, 2026-11-26). Same palette and order as the
zoned sales maps. Selection keeps the zone fill and adds a thick outline; a
zone key under the toolbar lists each zone's colour, code and seat count.
Seats with tickets carry a lock badge in place of the old green fill. The
sales maps still fill by zone only when the flag is on.

## Wheelchair in an overflow seat, and editor decisions (added 2026-11-27)

Decisions made with Jeremy on 2026-11-26 and 2026-11-27:

1. **Overflow seats can be booked with a wheelchair.** All three features
   offer the "remain in my wheelchair" checkbox; `Seat#accessible?` is true
   for wheelchair, removable and overflow (`wheelchair_icon?` is gone).
   `Seat::WHEELCHAIR_FEATURES` stays for the two dedicated positions, used
   only by the seat map's "block with an overflow seat needs a wheelchair or
   removable seat" check.
2. **"Hold one other seat."** A block is in use while any featured seat in it
   is booked with a wheelchair. Each overflow seat then gives up exactly one
   seat: itself when Available or already N/A; and when a patron has it
   (the wheelchair, or, since decision 8, anyone else), a substitute: a seat of the block already N/A first (so the hold never
   moves between recomputes), else the Available seat nearest in label order
   (tie to the lower label), else a conflict on the nearest seat a patron has
   without a wheelchair (the overflow seat itself when its patron is not in
   a wheelchair). No seat counts twice. Example, block W1 = A-06, A-07
   wheelchair, A-08 removable, A-09 overflow: a wheelchair at A-06 holds
   A-09; a wheelchair at A-09 holds A-08. Every N/A seat the rule does not
   call for is released. Rule in `OverflowHoldBlockPlan`.
3. **Editor toolbar boxes** apply their edit when focus leaves the box, not
   only on Enter.
4. **Adding a seat:** Cmd-click (Ctrl-click off macOS) on empty map adds a
   seat; the New Seat form is removed.
5. **A new seat's label** follows the style of the nearest seat.
6. **Overflow seats show the wheelchair icon** on sales maps, like wheelchair
   and removable seats.
7. **Remain or transfer, per seat** (product owner, 2026-11-27). On a
   wheelchair, removable or overflow seat the dialog's checkbox becomes a
   three-way choice: not using a wheelchair (default), "I use a wheelchair
   and will transfer to the seat", "I will remain in my wheelchair".
   `seat_assignments.accessibility` holds `wheelchair` (remain) or
   `transfer`. Remain holds a seat in the block exactly as before
   (`SeatAssignment#wheelchair?` means remain only); transfer holds nothing
   and counts as an ordinary patron seat for the hold rule, but is recorded,
   shown to staff (hover text, order page; no map marker since decision 9)
   and queues the box-office alert (`wheelchair_user?`). The order
   page's switch is three-state; Change Seating carries either value onto
   an accessible seat.
8. **Whoever holds the overflow seat** (product owner, 2026-11-27). Each
   block gives up one seat per overflow seat when a wheelchair is in it,
   whoever holds the overflow seat. An overflow seat a patron without a
   wheelchair has (sold, in a cart, or a transfer patron) is no longer a
   conflict: its patron keeps it and a substitute is held, chosen as in
   decision 2. The box-office alert names a seat to reseat only when the
   block has no free seat to give up. When that patron's cart is released
   or their order refunded, the next recompute holds the overflow seat
   itself and releases the substitute. An overflow seat in a cart with the
   wheelchair flag still gives up nothing until its order completes.
9. **Taken wheelchair seats look taken** (product owner, 2026-11-27). On
   staff maps a wheelchair, removable or overflow seat taken by another
   order shows as an ordinary taken seat (pale disc, small cross); the
   `seat--wheelchair-in-use` and `seat--wheelchair-transfer` markers and
   their legend entries are gone. Removable and overflow rings show on
   open seats only (CSS `:not(.unavailable)`); a taken or house-held seat
   looks like any taken seat, and the hover text still names the feature.

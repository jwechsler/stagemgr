<!--
DRAFT for release/2026-11e (feat/seat-features). Facts only, written by an
agent: Jeremy rewrites this in his own voice before it goes out. Every
[JEREMY: ...] marker needs his words or a fact the agent did not have.
-->

**DRAFT -- not for sending**

Hi all,

[JEREMY: opening -- why now (wheelchair positions drawn by hand on every seat map; the checkbox nobody could see), and what to look for]

————————

## Seat maps are easier to read

* **Taken seats** are a pale grey with a small cross, instead of a dark grey disc.
* **Zones** fill the seat with the zone's color (on maps set to "Present as zoned"), instead of a thin colored border.
* **A legend** sits under every seat map: Available (or one entry per zone), Your seats, Taken, and Wheelchair accessible.
* **Wheelchair seats are drawn from the seat data**, not painted into the picture. Patrons see the same wheelchair icon on every wheelchair position.

[JEREMY: anything you want to say about how they look in Safari, or a map to go look at]

————————

## The wheelchair checkbox shows up (it didn't)

**Before:** when someone picked a wheelchair seat, the ticket popup was supposed to ask whether they'd stay in their wheelchair. The question was there, but hidden, [JEREMY: since when -- the plan says 2019] so nobody ever saw it, nothing was ever recorded, and the box office wheelchair alert for reserved seating never went out.

**Now:** it shows on wheelchair seats, on the public order pages and in box office order entry. Tick it and the order records a wheelchair space on that seat, the confirmation email says "A wheelchair space is set for A-06.", and the box office gets the wheelchair alert.

————————

## Overflow seats hold themselves

Seats around a wheelchair position can now be marked as **overflow**, grouped with the wheelchair seat in a **block**. When a wheelchair booking in that block is completed, the overflow seats are held automatically: they show as taken and can't be sold. When the wheelchair booking is refunded, cancelled, moved somewhere else with Change Seating, or switched off, they go back on sale.

If an overflow seat was already sold, that patron keeps it and the nearest free seat in the block is held instead. Only when the block has no free seat left does the alert email list one under **Needs action** so you can reseat that patron.

There's also a **removable** marking for seats that come out to make room for a wheelchair. Patrons see them as wheelchair seats; on our maps they have a dashed ring while they're still open.

[JEREMY: example from our own rooms -- which blocks you set up]

————————

## Wheelchair in use, after the fact

[JEREMY: who asks for this -- the patron who calls after booking]

On a reserved-seating order's page, the Tickets box has a **Wheelchair in use** line for each wheelchair or removable seat on the order, with **Turn on** / **Turn off**. It holds or releases the overflow seats the same way and goes into the order history. Our own seat maps (box office order entry and Change Seating) also show which seats are removable or overflow; patrons never see that. A taken seat looks the same on our maps as on theirs, whoever has it.

————————

## Fixed separately: confirmation emails on mixed orders

[JEREMY: who hit it] Confirmation emails failed for any order that mixed a wheelchair-tagged seat with an ordinary one. That was fixed on its own in PR #137. [JEREMY: whether it already went out as a hotfix, and roughly how many orders]

————————

## What has to happen at deploy

On each seat map's edit page in production:

1. Upload the edited base image (wheelchair symbols removed, wheelchair seats the same size as the rest) and its geometry CSV. [JEREMY: the files are in `~/dev/wit/seat-map-refresh/` (`edited/`, `geometry/`); confirm which maps -- the plan lists 1, 3, 4, 5 and 6]
2. Open the Seat Map Editor and mark the removable and overflow seats and their blocks, then Save. [JEREMY: who does this, and before which performance]

Not before the deploy: the new CSVs use the new block column.

The manual has the details: Setup > Seat Maps ("Wheelchair Seats, Blocks and Overflow"), Seat Map Editor, and Ticketing > Seat Selection.

Jeremy

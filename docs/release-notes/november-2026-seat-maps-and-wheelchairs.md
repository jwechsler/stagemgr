Hi all,

A lot of changes around wheelchair seating and seat map clarity, all connected with our upcoming production at the Biograph.  I’ve tried to make unavailable seating clearer, fixed a big bug with convertible seating that I accidentally created in 2019 (!) and done a bunch of visual fixes to allow for zoned pricing of seats.

## Seat maps are easier to read

* **Taken seats** are a pale grey with a small cross, instead of a dark grey disc.
* **Zones** fill the seat with the zone's color (on maps set to "Present as zoned"), instead of a thin colored border.
* **A legend** sits under every seat map: Available (or one entry per zone), Your seats, Taken, and Wheelchair accessible.
* **Wheelchair seats are drawn from the seat data**, not painted into the picture. Patrons see the same wheelchair icon on every seat a wheelchair can use: wheelchair, removable and overflow seats alike.


## The wheelchair question shows up (it didn't)

**Before:** when someone picked a wheelchair seat, the ticket popup was supposed to ask whether they'd stay in their wheelchair. The question was there, but displaying the question didn’t work for fixed seating so nobody ever saw it, nothing was ever recorded, and the box office wheelchair alert for reserved seating never went out.

**Now:** on every wheelchair, removable and overflow seat, on the public order pages and in box office order entry, the popup asks three ways: "I am not using a wheelchair" (the default), "I use a wheelchair and will transfer to the seat", or "I will remain in my wheelchair". Remaining records a wheelchair space on that seat and holds a seat in its block (below). Transferring is just noted on the seat and holds nothing. Either way the confirmation email says so ("A wheelchair space is set for A-06." or "We have noted that you will transfer from your wheelchair at A-07."), the box office gets the wheelchair alert, and the house management report lists the seat under Special Requests.

————————

## Overflow seats hold themselves

Seats around a wheelchair position can now be marked as **overflow**, grouped with the wheelchair seat in a **block**. When an order with someone remaining in their wheelchair in that block is completed, the block gives up one seat for each overflow seat in it, held automatically: it shows as taken and can't be sold. When the wheelchair booking is refunded, cancelled, moved somewhere else with Change Seating, or set to transfer or not in use, it goes back on sale.

The seat given up is the overflow seat itself if it's free. If someone already has it (sold, sitting in a cart, or the wheelchair user booked it), that patron keeps it and the nearest free seat in the block is held instead. Only when the block has no free seat left does the alert email list one under **Needs action** so you can reseat that patron.

There's also a **removable** marking for seats that come out to make room for a wheelchair. Patrons see removable and overflow seats as wheelchair seats; on our maps removable ones have a dashed ring and overflow ones a dotted ring while they're still open. For our purposes, every wheelchair accessible position is removable.

## Wheelchair in use, after the fact

If someone calls back to clarify wheelchair needs, you can now update the ticket order accordingly.

On a reserved-seating order's page, the Tickets box has a **Wheelchair:** line for each wheelchair, removable or overflow seat on the order. It says what's set for the seat now and gives you a button for each of the other two: **Remains in chair**, **Transfers** or **Not in use**. Remains in chair holds a seat in the block exactly as a booking does; the other two let it go back on sale. Every change goes into the order history, and anyone who can use Update seating on the order can use it. Our own seat maps (box office order entry and Change Seating) also show which open seats are removable or overflow; patrons never see that. A taken seat looks the same on our maps as on theirs, whoever has it.

## Fixed separately: confirmation emails on mixed orders

Confirmation emails failed for any order that mixed a wheelchair-tagged seat with an ordinary one. This has been going on for…. er a long long time.  Fixed now!

————————

As always, the manual has the details: Setup > Seat Maps ("Wheelchair Seats, Blocks and Overflow"), Seat Map Editor, and Ticketing > Seat Selection.

Jeremy

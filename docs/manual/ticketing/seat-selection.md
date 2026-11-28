# Seat Selection

!!! info "Role: Box Office Staff, Administrators"
    The seat map interface is used whenever creating or modifying orders for reserved seating performances. Understanding how to navigate and use the seat map efficiently is essential for box office operations.

**Navigation:** Stagemgr > Orders > Ticket Orders > New Ticket Order > [Select Reserved Seating Performance]

## Overview

The seat map interface provides a visual representation of the venue layout. It displays every seat in the house, color-coded by status, and allows staff to reserve and release seats in real time during order creation.

## Seat Map Display

![Seat map display showing the stage, available and taken seats, a front row of wheelchair-accessible seats, and the legend underneath](../assets/images/screenshots/setup-seat-map-display.png)

### Seat Status Colors

A legend under the seat map explains the markings it uses.

| Legend entry | Looks like | Meaning |
|--------------|------------|---------|
| **Available**, or one **Zone** entry per zone | Solid blue; on a map set to **Present as zoned**, the zone's color | Seat is open and can be selected |
| **Your seats** | Green | Seat is selected for the current order |
| **Taken** | Pale grey with a small cross | Seat is sold, on hold, in someone else's cart, or [held for a wheelchair](../setup/seat-maps.md#overflow-holds) |
| **Wheelchair accessible** | The wheelchair icon on its own, with no circle behind it | A wheelchair, removable or overflow seat; shown only on maps that have one |

Staff seat maps -- admin order entry and **Update seating** (Change Seating) -- add markers that patrons never see:

| Legend entry | Looks like | Meaning |
|--------------|------------|---------|
| **Removable** | Wheelchair icon with a dashed ring (open seats only) | A seat that can be taken out for a wheelchair |
| **Overflow** | Wheelchair icon with a dotted ring (open seats only) | An overflow seat: while a wheelchair is booked in its block, the block gives up a seat for it |

On a staff map, hovering over a wheelchair, removable or overflow seat shows its label, feature and block, for example "A-09 · overflow · block W1 · held for a wheelchair in this block". The rings show on open seats only: a taken or house-held seat looks like any other taken seat, whatever its feature, and hovering over it still names the feature. A seat booked with a wheelchair space adds "wheelchair in use", a seat whose patron transfers from a wheelchair adds "wheelchair user, transfers to seat", and any seat its block has given up for a wheelchair adds "held for a wheelchair in this block".

### Navigating the Map

The seat map displays the venue from the audience perspective (stage at the top). Sections, rows, and seat numbers are labeled. For larger venues, you may need to scroll or zoom to locate specific seats.

## Selecting Seats

### Reserve a Seat

1. Locate the desired seat on the map
2. Click the seat to select it
3. The seat turns green, the **Your seats** marking in the legend
4. The seat is temporarily held for your order while you complete the form

You can select multiple seats by clicking each one individually.

### Deselect a Seat

1. Click an already-selected seat
2. The seat returns to **Available** status
3. The temporary hold is released immediately

### Temporary Holds

When you select a seat on the map, it is placed in a **temporary hold** for the duration of your order creation session. This prevents other staff members from selecting the same seat simultaneously.

!!! warning "Session Timeout"
    Temporary holds are released if the order form is abandoned or the session times out. Do not leave an order form open indefinitely with seats selected, as the holds will eventually expire and the seats may be claimed by another order.

## Assigning Ticket Classes

Ticket classes are assigned **at the moment a seat is clicked**, not as a follow-up step. Clicking an available seat opens a popup that lists the ticket classes available for the performance:

![Ticket class popup with classes, prices, and a donation override field](../assets/images/screenshots/ticketing-admin-rs-class-popup.png)

1. Click an available seat on the map.
2. The popup shows each eligible ticket class, its price, and a **Select** button.
3. Click **Select** for the appropriate class. The popup closes, the seat is reserved with that class, and a row is added to the **Selected Seats** list.
4. The total quantity and order total update live as seats are added.

The Selected Seats list shows **one row per seat** -- not one row per ticket class. Each row displays the seat label, the class assigned to it, a quantity of 1, the price, and a remove (**×**) button:

![Selected Seats list with a row per seat, individual prices, and remove buttons](../assets/images/screenshots/ticketing-admin-rs-populated.png)

| Example Ticket Class | Typical Use |
|----------------------|-------------|
| Adult | Standard full-price ticket |
| Senior | Discounted rate for seniors |
| Student | Discounted rate for students |
| Child | Discounted rate for children |
| Comp | Complimentary ticket (no charge) |
| Donation / Pay-What-You-Can | Buyer-chosen price (see below) |

### Per-Seat Donation Pricing

Ticket classes configured with a **Donation** type (often labeled "Pay-What-You-Can" or similar) display a price input in the popup instead of a fixed price.

1. Type the desired amount in the price field.
2. Click **Select**. The seat is reserved with that custom price.
3. The Selected Seats row shows the override price for that specific seat.

Because each seat carries its own donation override, two seats sharing the same Donation class can be priced independently in the same order -- one buyer might pay $15 for their seat while a companion pays $35 for theirs.

!!! tip "Web-Visible vs Back-Office Classes"
    On the **admin** new-order page, the popup lists every ticket class for the performance, including back-office classes (comps, internal codes, etc.). On the **public** ticketing page, the popup is automatically limited to web-visible classes so buyers never see staff-only options.

### Removing a Seat

Selected seats can be released two ways:

- **Click the seat on the map again** -- it returns to Available and disappears from the list.
- **Click the × button** on its row in the Selected Seats list -- same effect.

The total quantity and order total update immediately.

!!! note "Seats on Paid Orders"
    Once an order has been paid, its seats cannot be released or new priced seats added from the seat map outside of the order's own workflows. To move a paid order's seats use **Update seating** (Change Seating) or an [Exchange](exchanges.md); to add seats use [Add to Order](add-to-order.md), where new seats are only held until the addition is paid.

## Wheelchair Seating

Wheelchair, removable and overflow seats carry the wheelchair icon on the seat map. All three offer the wheelchair choice, and any of them can be sold to any patron. A **wheelchair space** is recorded only when the patron will remain in their wheelchair; a patron who transfers from a wheelchair into the seat is recorded on the seat but holds nothing. How wheelchair seats, blocks and overflow holds are set up is explained in [Wheelchair Seats, Blocks and Overflow](../setup/seat-maps.md#wheelchair-seats-blocks-and-overflow).

### Booking a Wheelchair Space

1. Click a wheelchair, removable or overflow seat. The ticket type dialog opens with the note *This seat can be used with or without a wheelchair.* and three choices:
    - *I am not using a wheelchair* (selected each time the dialog opens)
    - *I use a wheelchair and will transfer to the seat*
    - *I will remain in my wheelchair*
2. Pick the choice that fits the patron.
3. Click **Select** for the ticket type.

![Ticket type dialog for seat A-09 with the note "This seat can be used with or without a wheelchair." and three choices: not using a wheelchair (selected), transfer to the seat, and remain in the wheelchair](../assets/images/screenshots/ticketing-seat-wheelchair-choice.png)

The choice is made per seat. It appears on the public order pages and in admin order entry, and only for wheelchair, removable and overflow seats. Companions can take any neighboring seat in the usual way.

| Choice | What it does |
|---|---|
| Not using a wheelchair | Nothing is recorded; the seat is an ordinary booking. |
| Transfer to the seat | Recorded on the seat, shown to staff on the order page and in the staff seat map's hover text, and named in both emails. Holds no other seat. |
| Remain in the wheelchair | Records a **wheelchair space**: once the order is completed, the seat's block gives up a seat for it. |

When the order is completed:

- The patron's confirmation email says *A wheelchair space is set for A-06.* for each seat where they remain in their wheelchair, and *We have noted that you will transfer from your wheelchair at A-07.* for each seat they transfer to (several seats are listed together).
- For a wheelchair space, the seat's block gives up one seat for each overflow seat in it, [held automatically](../setup/seat-maps.md#overflow-holds): the overflow seat itself, or its nearest free neighbor when a patron (the wheelchair user or anyone else) already has the overflow seat. A transferring patron's seat holds nothing, and is treated like any other patron's seat.
- If a wheelchair notification address is configured (see [Email Configuration](../setup/email-configuration.md#system-email-addresses)), the box office receives a wheelchair alert email for either choice. It lists *Remaining in wheelchair at* and *Transferring from wheelchair at* (each only when there is such a seat) and the seats held. Only when the block has no free seat left to give up is a seat listed under **Needs action**, with that patron's order number: reseat that patron with **Update seating**.

### Wheelchair on an Existing Order

Patrons often mention a wheelchair after booking. On the order page, the **Tickets** box has a **Wheelchair:** line listing each wheelchair, removable or overflow seat on the order, with its state in words (**remains in wheelchair**, **transfers to seat** or **not in use**) and a button for each of the other two states: **Remains in chair**, **Transfers** and **Not in use**. Theater users, box office staff and administrators can use it. The line appears only when the order has such a seat.

![Order page Tickets box showing Reserved Seating A-05,A-06, the Update seating button, and a Wheelchair line with each seat marked not in use and its Remains in chair and Transfers buttons](../assets/images/screenshots/ticketing-admin-order-wheelchair-control.png)

- **Remains in chair** records a wheelchair space on that seat and holds the seats its block gives up. The notice confirms it, for example *Wheelchair space set for A-06. Overflow seat A-09 is now held.*, or *Wheelchair space set for A-09. Seat A-08 is now held.* when the wheelchair is in the overflow seat.
- **Transfers** records that the patron transfers from a wheelchair into the seat, for example *A-06: patron transfers from a wheelchair.* It holds nothing; if the seat had a wheelchair space, seats the block no longer needs to give up go back on sale, and the notice says so.
- **Not in use** clears the seat, for example *Wheelchair space removed from A-06.* Seats the block no longer needs to give up go back on sale, and the notice says so.
- If a patron already has the overflow seat, another free seat of the block is held instead, as at booking. Only when the block has no free seat left does the switch show a warning naming a seat and the order holding it, so you can reseat that patron; the switch still takes effect.

Each change is recorded in the order history, for example *Wheelchair for A-06 set to: transfers to seat*. The switch does not send the wheelchair alert email.

!!! tip "Know Your Venue"
    Familiarize yourself with the location of all wheelchair positions in your venue. Patrons requiring accessible seating should be directed to these designated areas.

## Releasing Held Seats

If seats are currently on hold (from a hold order or another process), they can be released back to available inventory:

1. Held seats appear as **Taken** on the map
2. If you have permission, you can release a held seat by selecting the appropriate action
3. Released seats immediately become available for selection

!!! warning "Releasing Holds"
    Releasing a held seat removes it from the hold order that reserved it. Only release holds when you are certain the original reservation is no longer needed.

## Best Practices

### Filling the House

When patrons have no seat preference, follow these guidelines for selecting seats:

1. **Start from center** -- fill center sections before sides
2. **Fill front-to-back** -- unless the patron requests otherwise
3. **Keep groups together** -- avoid splitting parties across rows or sections
4. **Leave accessible seats open** -- do not assign wheelchair positions to non-disabled patrons unless the house is nearly full

### Handling Seat Conflicts

If two staff members attempt to select the same seat simultaneously:

1. The first selection creates a temporary hold
2. The second staff member will see the seat as **Taken**
3. The second staff member should select a different seat
4. Temporary holds resolve automatically if the first order is not completed

### Large Group Orders

For large groups requiring many seats together:

1. Identify a section with enough contiguous available seats
2. Select seats row by row to keep the group together
3. Assign ticket classes after all seats are selected
4. Use the **Notes** field on the order to record group details

## Troubleshooting

| Issue | Resolution |
|-------|------------|
| Seat appears occupied but patron says it should be available | Check the order assigned to that seat; it may need to be refunded or canceled |
| Cannot select a seat | Verify the seat is not held, occupied, or blocked. Check permissions. |
| Seat map is not loading | Verify the performance has a seat map assigned. Refresh the page. |
| Temporary hold expired | Re-select the seat. If it was claimed, choose an alternative. |

# Digital Tickets

!!! info "Role: Box Office Staff, House Managers, Administrators"
    Box office staff choose how an order's tickets are delivered, handle digital orders at the window and manage the scanner devices ushers use at the door. Administrators turn digital tickets on for a venue.

A **digital ticket** is a QR code emailed to the patron in place of tickets held at the box office. At the door, an usher scans the code with a paired phone running the Stagemgr Scan app, and the scan marks the order **Fulfilled**. Nothing is printed for a digital order, and the box office cannot fulfill one; only a door scan does.

Digital tickets are per order: one code admits the whole order.

!!! note "The scanner app: Stagemgr Scan"
    Ushers scan with **Stagemgr Scan**, an Android app kept in its own repository, [stagemgr-scan](https://github.com/jwechsler/stagemgr-scan). Installing it on a phone and using it at the door are covered there. This page describes what happens on the Stagemgr side: how orders become digital, how scanner devices are paired, and what a scan does to an order. Until your ushers have the app, see [Admitting a Digital Order at the Box Office](#admitting-a-digital-order-at-the-box-office).

---

## Turning Digital Tickets On for a Venue

A venue offers digital tickets when a **Digital ticket** visit block applies to it. There is no separate switch.

1. Go to **Options > Building > Locations** and open the location the venue belongs to.
2. Click **Add block**.
3. Choose the kind **Digital ticket**, give it a title (for example "Your digital ticket") and write the text patrons see above their code, such as "Show this code on your phone at the door."
4. Under **Applies to**, choose **All venues at** the location, or **Only** the venues that should offer digital tickets.
5. Click **Create Visit block**.

![New visit block form with the title "Your digital ticket", the kind Digital ticket, the text patrons see, and Applies to set to all venues at the location](../assets/images/screenshots/digital-tickets-visit-block-form.png)

A venue can have only one digital ticket block. A block for all venues at a location conflicts with any other digital ticket block there, and two limited blocks cannot share a venue.

The digital ticket block is not part of the "About your visit" list. It prints at the top of digital-ticket emails, directly under the ticket summary, so it has no position: on the location page it is listed first, above the numbered blocks, marked **(Digital ticket)**, with "Shown at the top of digital-ticket emails" in place of the move buttons. Orders that pick up at the box office never see it.

![A location's visit information list with the digital ticket block first, unnumbered and marked (Digital ticket), above the numbered blocks](../assets/images/screenshots/digital-tickets-visit-block-list.png)

To give box office pickup orders their own instructions, add a **Non-digital ticket** block. It is sent only with in-person orders that are not digital, in the same place under the ticket summary, and does not affect whether the venue offers digital tickets. A venue can have both blocks. See [Locations](../setup/locations.md#the-non-digital-ticket-block).

Each venue's page shows **Digital tickets: offered**, with a link to the block, or **not offered**.

To stop offering digital tickets at a venue, delete the block or change its **Applies to** so the venue is no longer included. Orders already placed as digital stay digital and their codes still admit. New orders at that venue are box office pickup, and a pickup order there cannot be switched to digital.

### Previewing the Email

When at least one venue at the location offers digital tickets, the location's **Email preview** section adds **Preview digital confirmation** and **Preview digital reminder**. They show the email a digital-ticket patron receives, with a sample QR code. They appear only while the venue chosen in **Preview for** offers digital tickets.

See [Locations](../setup/locations.md#the-digital-ticket-block).

---

## What Patrons See

### At Checkout

At a venue that offers digital tickets, the public order form asks **How would you like your tickets?**:

- **Email me a digital ticket** (selected by default) -- "Show the code on your phone at the door."
- **Pick up at the box office**

![The "How would you like your tickets?" choice on the public order form, with Email me a digital ticket selected](../assets/images/screenshots/digital-tickets-checkout-choice.png)

The confirm page repeats the choice: "Tickets: digital ticket by email" or "Tickets: pick up at the box office". At a venue without digital tickets there is no choice, and tickets are held for pickup as usual.

After a digital order is placed, the order page says the digital ticket has been emailed to the patron's address and to show its code at the door.

### The Email

The confirmation and reminder emails of a digital order say the digital ticket is below, in place of the "Your tickets will be waiting at the box office" sentence. Under the ticket summary they show:

- The digital ticket block's title and text
- The QR code
- The order number with the ticket count ("Order #1234 · 2 tickets"). Reserved seats are listed in the email's seating sentence.

If the venue no longer offers digital tickets when the email is sent, the code still appears, under the heading "Your digital ticket".

### The Code's Public Page

Scanning the QR code with an ordinary phone camera opens a public page headed "*Production name* Digital Ticket" with the production's image, when it has one, and the line "Show the QR code in your email to the usher at the door." Until the order is Fulfilled it shows no date, order number, name, seats or code, whatever the order's status.

Once the order is Fulfilled (scanned at the door, or printed), the patron is already inside, so the page helps them find their seats. Under the heading it shows the performance's date and time, and in place of the usher line it says "You're checked in." followed by "Your seats" and the seat labels in large type ("Your seat" for one), or, for general admission, "General admission · 2 tickets". It still shows no name, order number or code.

![The public ticket page of a checked-in order: the performance date and time, the production image, You're checked in, and the seat labels in large type](../assets/images/screenshots/digital-tickets-public-page-checked-in.png)

Opening the page never admits anyone or changes the order; only a scan from a paired scanner device does. A code that matches no order opens the "unavailable" page.

---

## Box Office Entry

When you enter an order for a performance at a digital-ticket venue, the order form has a **Tickets** choice:

- **Email a digital ticket** -- "Needs the patron's email address."
- **Pickup at box office**

The form selects the choice that fits the performance. **Email a digital ticket** is selected when the performance starts more than two hours from now (an advance or phone sale). **Pickup at box office** is selected when it starts within two hours or has already started (a walk-up). Once you choose an option by hand, picking a different performance does not change it. A Physical Only ticket class still forces pickup. The Add to Order form has no delivery choice: the added tickets take the delivery of the order they join.

A digital order needs a real email address for the buyer. If you place an order as digital with no real email address for the patron, it is placed as box office pickup, and the confirmation message adds "No email address was entered, so the tickets will be picked up at the box office."

Orders created without an order form, such as imports and automatic flex pass reservations, are box office pickup.

---

## Physical Only Ticket Classes

Some tickets must be collected in person, for example student tickets where you check ID. Set **Admission type** to **Physical Only** on the [ticket class](../productions/ticket-classes.md#physical-only-tickets) (or default or resourced ticket class).

An order holding any tickets of such a class cannot be digital, on the public form or at the box office. Once one of those tickets is selected, the digital choice is disabled, pickup is selected, and a line explains why: "Student tickets must be picked up at the box office, so this order cannot be a digital ticket." Stagemgr applies the same rule when the order is saved, whatever the form sends.

---

## Changing a Placed Order's Delivery

On the order page, the **Tickets** box shows **Digital ticket** or **Box office pickup** in bold on the left of the delivery line under the seating line (under the ticket list for general admission). Box office users and administrators see a button on the right while the order is **Hold**, **Processed** or **Unclaimed**. The Notes form has no delivery options.

![Tickets box of a Processed digital order, with Digital ticket in bold under the seating line and the Issue Paper Ticket button on the right](../assets/images/screenshots/digital-tickets-order-delivery-line.png)

- **Issue Digital Ticket** (on a pickup order) makes the order digital with one click and emails the confirmation again with the code. It appears only when the venue offers digital tickets, no ticket class on the order is Physical Only, and the patron's address has a real email. There is nothing to save.
- **Issue Paper Ticket** (on a digital order) makes the order box office pickup with one click. Nothing is emailed or printed, and the code already emailed no longer admits; a scan of it answers **see box office**. The order page then shows **Fulfill Order**, which prints the tickets.

---

## Fulfilling and Printing

**A digital order is never printed. To print its tickets, issue a paper ticket first.**

| Action | What it does with a digital order |
|--------|-----------------------------------|
| **Fulfill Selected** on the orders list | Skips it. A notice says how many digital ticket orders were skipped; "they are fulfilled by scanning at the door." Other selected orders are fulfilled as usual. |
| **Print Tickets** on the Reports page | **Print** leaves it out; digital orders are fulfilled by scanning at the door. **Download** lists it, with a check mark under **Digital Ticket**. |
| **Fulfill Order** on the order page | Not offered. A digital order's page has no **Fulfill Order** button. Click **Issue Paper Ticket** first; the order becomes box office pickup and **Fulfill Order** appears. |

On the orders list, and on the order lists of the customer and flex pass pages, a digital order shows a small phone icon after its order number. Hovering over the icon reads "Digital ticket".

![Orders list filtered to one performance, each digital order showing a phone icon after its order number](../assets/images/screenshots/digital-tickets-orders-list-icon.png)

### Admitting a Digital Order at the Box Office

Without a scanner device, admit a digital-ticket patron from the order page. In the **Tickets** box click **Issue Paper Ticket**, then press **Fulfill Order**. The order becomes box office pickup, its tickets print, and it is marked Fulfilled with paper tickets once the printer accepts them, as for any pickup order. The patron's emailed code no longer admits after that.

---

## Exchanges, Splits and Add to Order

- **Exchange**: the new order keeps the original's delivery choice when the new performance's venue offers digital tickets and the new tickets allow it; otherwise it is pickup. A digital new order has its own new code. The original order's code is no longer valid. Use **Resend Confirmation** on the new order if the patron needs the new code.
- **Split**: each new order keeps the original's delivery choice and gets its own new code. The original order's code is no longer valid. Use **Resend Confirmation** on each new order to send its code.
- **Add to Order**: the order keeps its delivery choice and its code. If the added tickets include a Physical Only class, the order becomes box office pickup and the message says so ("Student tickets must be picked up at the box office, so this order is now box office pickup."); a code already emailed then scans as **see box office**.

---

## Scanner Devices

!!! info "Box office staff and administrators"
    Box office staff and administrators can see the scanner devices page and add, edit, pair or revoke devices. Ushers need no Stagemgr login: the paired phone is the credential.

**Navigation:** Options > Building > Scanner devices

A scanner device is one usher's phone. The list shows each device's **Name**, its **Venue** (or All venues), **State** (Paired, Awaiting pairing until a time, Not paired, or Revoked), when it was **Last seen**, and its **Scans today**.

![Scanner devices list with Name, State, Last seen and Scans today columns, Pair again and Revoke buttons on each row, and the Add device button](../assets/images/screenshots/digital-tickets-scanner-devices.png)

### Adding and Pairing a Device

1. Click **Add device**.
2. Enter a **Name** that tells the phones apart, for example "Lobby phone 1".
3. Choose a **Venue** for a phone that works one room's door, for example "Studio Two". Leave it on **All venues** for a phone that covers every room. Click **Add device**.
4. The pairing page shows a QR code. Open Stagemgr Scan on the phone and scan it.

The pairing code works once and expires 15 minutes after it is shown; the page gives the expiry time. It is shown only once: reloading the page does not show it again. If it expires or the page is closed first, use **Pair again**.

### Choosing a Venue

A device assigned to a venue admits tickets for that venue only. A ticket for another venue gets **Wrong performance**, and the phone names the ticket's venue, date and time, so the usher can send the patron to the right door. A device on **All venues** admits tickets for every venue.

For offline scanning, a phone keeps a list of the day's tickets. A device assigned to a venue holds only that venue's tickets; a device on All venues holds every venue's.

### Editing a Device

Click **Edit** on a device's row or its page to change its **Name** or **Venue**, then click **Save device**. The phone stays paired: there is no new pairing code to scan. It picks up a changed venue the next time it refreshes its list. A revoked device cannot be edited.

### Pair Again

**Pair again** issues a new pairing code. Use it to set up a replacement phone, or when the first code expired. If the device is already paired, Stagemgr asks first: the phone paired now stops scanning at once.

### Revoking a Device

**Revoke** stops the phone scanning immediately, for a lost phone or one that is leaving service. A revoked device cannot be paired again; add a new device instead. Devices are never deleted, so their scans remain in the record.

### A Device's Page

Click a device's name to see its venue, when it was added and by whom, when it was last seen, and its 50 most recent scans with the time, result, whether the scan was made offline, and the order.

---

## What a Scan Does

Each scan is judged by Stagemgr against the order as it stands at that moment:

| Result | When | What happens to the order |
|--------|------|---------------------------|
| **Admitted** | A digital order, Processed, scanned within 90 minutes of its performance's start time, before or after | Marked **Fulfilled**, recorded as fulfilled digitally at the scan time. Nothing prints. |
| **Wrong performance** (another venue) | The device is assigned to a venue and the ticket is for a different one. This check comes before Already admitted and See box office. The warning names the ticket's venue, date and time, for example "Ticket is for another venue: Studio Two, 12/18/2026 at 7:30PM" | Nothing |
| **Already admitted** | The order is already Fulfilled, by an earlier scan or by printing | Nothing. The usher is told when it was first admitted, and by which device or with paper tickets. |
| **Wrong performance** | A digital order, Processed, scanned more than 90 minutes from its performance's start time: a ticket for another day, or for another performance the same day. The warning shows the ticket's own date and time | Nothing |
| **See box office** | The order was switched to pickup, is on Hold or Unclaimed, or cannot be admitted as it stands | Nothing. The patron is sent to the box office. |
| **Not valid** | The code matches no order, or the order was refunded, canceled, exchanged or split | Nothing |

Every scan, whatever its result, is recorded with its device and time.

If two phones scan the same code at once, exactly one gets **Admitted**; the other gets **Already admitted**.

A phone that loses its connection can keep scanning and upload its scans later. Uploaded scans are judged the same way, at the time the phone recorded them. When two phones admitted the same order while one was offline, the earlier scan time is kept as the fulfillment time.

---

## Seeing How an Order Was Fulfilled

**On the order page**, under the buyer:

- An order admitted by a scan shows a **Door scans** panel listing its 20 most recent scans: the time, the result, the device and whether the scan was made offline. The admitted scan is the record of when and where the patron came in.
- "Fulfilled: Paper ticket, 12/12/26 06:58pm" for an order fulfilled by printing
- "Was fulfilled: Digital ticket" or "Was fulfilled: Paper ticket" for an **Unclaimed** order, which keeps how it had been fulfilled but not the time

![Order page of an order admitted at the door: the Buyer box with the Door scans panel beneath it, listing an Admitted scan and a later Already admitted scan from Lobby phone 1](../assets/images/screenshots/digital-tickets-order-door-scans.png)

Orders fulfilled before digital tickets were added read "Fulfilled: Paper ticket" with no time. Orders with only virtual or other tickets, which are fulfilled without printing, show no line.

Any order that has been scanned, including a printed order whose ticket was refused at the door, shows the **Door scans** panel below its fulfilment line.

**In reports**: the order-level CSV exports ([Production Attendees](../reports/production-attendees.md) and the [Daily Receipts](../reports/daily-receipts.md) download) have two columns, **fulfilled_via** (`digital`, `paper` or blank) and **fulfilled_at**.

**In analysis**: the [Ticket Revenue](../analysis/ticket-revenue.md#revenue-summary) summary has the rows **Fulfilled with paper tickets** and **Fulfilled digitally**.

---

## Related Pages

- [Fulfilling Orders](fulfilling-orders.md)
- [Printing Tickets](printing-tickets.md)
- [Locations](../setup/locations.md)
- [Ticket Classes](../productions/ticket-classes.md)
- [Order Lifecycle](../ticketing/order-lifecycle.md)
- [Scanner API](../developer/scanner-api.md) (for developers)
- [Stagemgr Scan](https://github.com/jwechsler/stagemgr-scan), the usher scanning app

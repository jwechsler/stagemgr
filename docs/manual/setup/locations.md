# Locations

!!! info "Required Role"
    **Administrator** or **Box Office** can create and edit locations and their visit information. Theater users have no access.

**Navigation:** Options > Locations

## What Is a Location?

A **location** is a physical building. Each [venue](venues.md) -- a room or stage -- sits in exactly one location, and several venues can share a location. Everything a patron needs to know about getting to the building belongs to the location, so every room in one building shares it:

- The street address
- Where tickets wait for pickup
- When the pickup window opens and when doors open
- Which ticket printer its tickets print on
- The **visit information blocks** sent to patrons with their tickets

### The Home Location

Exactly one location is the **home location**: your own building. Its address, pickup window and doors-open time are also the house facts printed on public order pages and in email wherever no particular performance is involved. To move it, tick **This is our own building** on the location that should be home and save; the box is cleared on the previous home location at the same time. It cannot simply be unticked on the current home location.

A venue at any other location counts as **external**. On the public now-playing widgets, an external venue lists only shows by the default theater or a co-production theater that are playing there now or open within the next two weeks, rather than always holding a slot for its current or next show. Patron emails for a performance away from the home location tell the patron where that performance is (see [What Patrons See](#what-patrons-see)).

## Creating a Location

1. Go to **Options > Locations**
2. Click **New Location**
3. Fill in the fields:

| Field | Required | Description |
|-------|----------|-------------|
| **Name** | Yes | The building's name, as patrons see it ("About your visit to *name*"). Must be unique. A leading "A", "An" or "The" is shown in lower case in the middle of a sentence ("About your visit to the Annex") and capitalised at the start of a sentence, in tables and where the name stands alone, however it was typed. |
| **Street address** | No | The street line of the address |
| **City, state and ZIP** | No | The second line of the address |
| **Pickup point** | Yes | Where tickets wait, as it reads in "Your tickets will be waiting at the ___". Defaults to "box office". |
| **Pickup window** | No | When tickets can be collected, e.g. "ninety minutes before curtain". Left blank, the sentence is omitted. |
| **Doors open (minutes before curtain)** | No | A whole number of minutes. Used by the built-in seating and admission block. |
| **Ticket printer** | No | The printer this building's tickets print on. **Default printer** uses the main ticket printer. Shown only when printers are named in the ticket printing setup, or when the location already has one. A printer the setup does not name here is listed as "(not configured here — prints to the default)" and is kept when you save. |
| **This is our own building** | No | Marks the home location. Exactly one location has it. Ticking it on another location and saving moves home there; it cannot simply be cleared on the current home location. |

4. Click **Create Location**

Locations cannot be deleted. To stop using one, move its venues to another location.

The location page shows the address, pickup details, ticket printer, the venues at the location, and its visit information blocks. Click **Edit location** to change the fields.

## Visit Information Blocks

A location's **visit information blocks** are the sections patrons receive in their confirmation and reminder emails: getting here, parking, accessibility, seating, anything else worth knowing before a visit. They are listed, in order, under **Visit information** on the location page.

The location's address is not added to the email automatically. If patrons should see it there, include it in a block, for example a "Getting Here" block.

### Adding a Block

1. Open the location from **Options > Locations**
2. Click **Add block**
3. Fill in the form:

| Field | Description |
|-------|-------------|
| **Title** | The heading patrons see above the block |
| **Kind** | **Text** for your own copy, **Seating and admission (built in)**, **Digital ticket** or **Non-digital ticket** (see below). Chosen when the block is created and cannot be changed afterwards. |
| **Text** | The block's content, in markdown. The editor shows a preview of how it looks in an email. Required for text blocks. |
| **Applies to** | **All venues at** the location, or **Only** the venues you tick |

4. Click **Create Visit block**

New blocks are added at the end of the list.

### Limiting a Block to Some Venues

Choose **Only:** under **Applies to** and tick the venues the block is for -- for example, a note about the stairs that applies to an upstairs room only. Patrons of the other venues at the location do not receive it. A block set to **All venues** also applies to venues added to the location later.

Each venue's page (**Options > Venues**, then the venue) lists the blocks its patrons receive, under **Visit information patrons receive**.

### The Built-In Seating and Admission Block

A location can have one block of the kind **Seating and admission (built in)**. It has no text of its own; it prints the standard seating rules for the performance:

- For a general admission production: that all seating is general admission, when doors open (from the location's **Doors open** field, if set), and either a line inviting special seating requests by phone or a note confirming the patron's own special request
- The late seating policy, which follows the production's late seating setting

Give it whatever title suits you, and place it in the list like any other block.

### The Digital Ticket Block

A **Digital ticket** block turns on [digital tickets](../house-management/digital-tickets.md) for the venues it applies to: patrons buying for those venues can choose an emailed QR code instead of box office pickup. Its title and text print at the top of digital-ticket emails, directly above the order's QR code, and nowhere else; orders picking up at the box office never see it.

- A venue can have only one digital ticket block. A block for **All venues** conflicts with any other digital ticket block at the location, and two blocks limited to some venues cannot share a venue.
- The block has no place in the visit information order. It is listed first on the location page, above the numbered blocks, marked **(Digital ticket)**, with "Shown at the top of digital-ticket emails" in place of the move buttons.

### The Non-Digital Ticket Block

A **Non-digital ticket** block is the counterpart of the digital ticket block: use it for information that only matters to patrons collecting tickets at the box office, such as where to queue or what to bring. Choose the kind **Non-digital ticket**, give it a title and text in markdown, and choose which venues it applies to (all, or only some).

- It is sent only with in-person orders that are not digital, in both confirmation and reminder emails. It prints directly under the ticket summary, in the place the digital ticket block occupies for a digital order.
- A venue can have only one non-digital ticket block, and may have both a digital and a non-digital block.
- It has no effect on whether a venue offers digital tickets; only a digital ticket block does that. At a venue with no digital ticket block, every in-person order is a box office pickup order and receives it.
- The block has no place in the visit information order. It is not part of the "About your visit" list and has no move buttons. It is listed on the location page above the numbered blocks, after the digital ticket block if there is one, with "Shown at the top of non-digital-ticket emails" in place of the move buttons.

### Ordering Blocks

Use the **↑** and **↓** buttons in a block's row to move it up or down. Patrons receive blocks in the order shown. Digital and non-digital ticket blocks cannot be moved (see above).

### Deleting Blocks

To remove a block, click **Delete** in its row.

### Sending a Sample

While editing a text block, click **Send sample email** in the editor's header. Stagemgr emails you, the signed-in staff member, a sample confirmation that includes the block as currently typed -- including changes you have not saved yet -- so you can check how it looks in a real mail client before saving.

## Previewing the Emails

Once a location has at least one venue, its page has an **Email preview** section below the visit information blocks. Click **Preview confirmation** or **Preview reminder** to see that email exactly as a patron would receive it, for a sample order of two tickets to a sample production at 7:30 PM one week from today. The email opens in a scrollable window; close it with the **×** button.

When the location has more than one venue, choose one from **Preview for** first: the preview shows the blocks that apply to that venue. With only one venue, the preview uses it.

When a venue at the location offers digital tickets, **Preview digital confirmation** and **Preview digital reminder** show the same emails for a digital-ticket order, with its block and a sample QR code. They appear only while the venue chosen in **Preview for** offers digital tickets.

Previews use the saved blocks. Nothing is saved and no email is sent.

## What Patrons See

In **confirmation and reminder emails** for an order with in-person tickets:

- An **About your visit to *location name*** section. It opens with "*Location name* is located at **street address**." when the location has a street address, then lists the blocks that apply to the performance's venue, in order. The section is left out when the location has no street address and no block applies, and for orders with only virtual or other non-in-person tickets.
- The pickup sentence names the location's **pickup point** ("Your tickets will be waiting at the box office"). A [digital ticket](../house-management/digital-tickets.md) order instead says its digital ticket is below, followed by the digital ticket block and the QR code. An in-person order that is not digital shows the non-digital ticket block, if one applies, under the ticket summary.
- For a performance away from the home location, the sidebar adds **Your performance is at:** with the location's name and address.
- The **Also playing** list shows up to three upcoming shows, picked at random from every show at the order's location (whichever company presents it), every show by the default theater or a co-production theater at any location, every show by any company at a location where the default theater or a co-production theater has a current or upcoming show, and every show by the order's own company. A show at a different location is labelled with that location's name. The label is left off when the location has the same name as the show's company.

Elsewhere:

- The public order confirmation page and the notice shown for in-person sales name the performance's location.
- The calendar (iCal) feed gives each event's location as the venue, the location and its address.

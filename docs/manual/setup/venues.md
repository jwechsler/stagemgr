# Venues

!!! info "Required Role"
    **Administrator** or **Box Office** can create and edit venues.

**Navigation:** Options > Building > Venues

## What Is a Venue?

A **venue** is a physical performance space -- a specific room or stage where performances take place. Unlike theaters (which represent companies), venues represent the actual spaces. Examples:

- "Mainstage" -- the main 100-seat theater
- "Studio" -- a smaller 65-seat flexible space
- "Upstairs Theater" -- a secondary performance space

Productions from any theater can be assigned to any venue. This allows multiple producing companies to share the same physical spaces.

Every venue belongs to one [location](locations.md) -- the building it is in. Several venues can share a location, which is how rooms in the same building share an address, a pickup point and the visit information patrons receive. A venue at any location other than the home location counts as **external**.

## Creating a Venue

![The venues list showing all available performance spaces](../assets/images/screenshots/setup-venues-list.png)

1. Go to **Options > Building > Venues**
2. Click **New Venue**
3. Fill in the fields:

| Field | Required | Description |
|-------|----------|-------------|
| **Name** | Yes | The venue name as it will appear in production setup and on the public website |
| **Location** | Yes | The building the venue is in. Create the location first under **Options > Building > Locations** if it is not listed. |
| **Ordinal Sort** | Yes | A number controlling the display order of venues in dropdown menus and lists. Lower numbers appear first. |
| **Ticket printer** | No | The box office whose printer prints this venue's tickets. See [Ticket Printer](#ticket-printer). |

4. Click **Create Venue**

## Ticket Printer

A venue's **Ticket printer** chooses the box office its tickets print at: a place with a machine running the ticket printing service. Orders for shows in the venue print there, whether from the batch print, **Fulfill selected** or one order at a time. **Default printer** (the setting when none is chosen) uses the main ticket printer.

The setting belongs to the venue, not its location, so two venues in one building can print at different box offices.

The list offers **Default printer**, every printer named in the ticket printing setup, and **CSV list (no printing)**. A printer the setup does not name here is listed as "(not configured here — prints to the default)": its tickets print on the default printer, and the setting is kept when you save. The venue page shows the ticket printer under the location, and the Venues list shows it in the **Printer** column.

**CSV list (no printing)** is for a venue that works from a list instead of printed tickets, such as a check-in list at the door. Nothing ever prints for it: Print Tickets queues the list of its reservations, and staff mark each order fulfilled by hand from the order page. See [Venues set to CSV list](../house-management/printing-tickets.md#venues-set-to-csv-list). Choose it deliberately; a printer that is only down for a while does not need it, since **Download** on the Print Tickets report gives the same list for any printer.

## Visit Information Patrons Receive

A venue's page lists, in order, the [visit information blocks](locations.md#visit-information-blocks) its patrons receive in their confirmation and reminder emails: the blocks of its location that apply to all venues there, plus any limited to this venue. The blocks are edited on the location page; follow **Edit these on the location page**.

Above the list, **Digital tickets** reads **offered** (with a link to the digital ticket block that applies) or **not offered**. A [non-digital ticket block](locations.md#the-non-digital-ticket-block) that applies to the venue is listed as "(Non-digital ticket: shown only with box office pickup orders)". See [Digital Tickets](../house-management/digital-tickets.md).

## Venue and Seat Maps

Each venue can have one or more **seat maps** associated with it. Seat maps define the seating layout for reserved-seating productions. When you create a production and assign it to a venue, you can then select one of that venue's seat maps.

A venue without any seat maps can still host general admission productions -- the production's capacity is set manually in that case.

See [Seat Maps](seat-maps.md) for instructions on creating seat maps.

## Editing and Deleting Venues

From the **Options > Building > Venues** list, use the **Edit** link to modify a venue's name, location, sort order or ticket printer. Use **Destroy** to remove a venue.

!!! warning
    Deleting a venue will fail if any productions are currently assigned to it. Reassign or delete those productions first.

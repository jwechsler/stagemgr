# Seat Maps

!!! info "Required Role"
    **Administrator** or **Box Office** can create and edit seat maps. Only **Administrators** can delete seat maps.

**Navigation:** Options > Building > Venues > [select a venue] > Seat Maps, or directly via the seat maps list

## What Is a Seat Map?

A **seat map** defines the seating layout for a reserved-seating venue. It consists of:

- A **base image** showing the physical layout of the space (stage, aisles, sections)
- A set of **seats** with row and location identifiers, positioned on the image using coordinate geometry

When a seat map is assigned to a production, that production becomes a **reserved seating** production -- patrons select specific seats during ticket purchase. The production's capacity is automatically set to the number of seats in the assigned seat map.

## Creating a Seat Map

![The seat map edit form with label, image upload, geometry file and Present as zoned fields](../assets/images/screenshots/setup-seat-map-form.png)

1. Navigate to the seat maps list
2. Click **New Seat Map**
3. Fill in the form:

| Field | Required | Description |
|-------|----------|-------------|
| **Label** | Yes | A descriptive name for this seat map (e.g., "Mainstage Standard", "Studio Cabaret Layout") |
| **Seating Map Image** | Yes | Upload an image file (JPG, PNG, GIF) showing the venue layout. Recommended size: **1200x900 pixels**. This image is displayed as the background when patrons and staff select seats. See [The Base Image](#the-base-image). |
| **Seating Geometry File** | No | Upload a CSV file defining each seat's position on the image. See format below. |
| **Present as zoned** | No | When checked, seating displays fill each available seat with its zone's color. Visual only -- zone matching rules always apply. See [Seat Zones and Zoned Pricing](seat-map-editor.md#seat-zones-and-zoned-pricing). |

4. Click **Create Seat Map**

### The Base Image

The base image shows the room: the stage, aisles, walls and any section names. The seats themselves, and everything about them, are drawn over it from the seat data:

- **Do not draw wheelchair symbols on the base image.** Every seat map draws the wheelchair icon on each wheelchair, removable and overflow seat from its `feature` (see [Wheelchair Seats, Blocks and Overflow](#wheelchair-seats-blocks-and-overflow)). A symbol printed on the image would show beside the icon and would stay put if the seat's feature changed.
- **Give wheelchair seats the same size as the other seats** in the room, lined up with their row. The icon is scaled to the seat's circle, so a small circle gives a small icon.

## Seat Geometry CSV Format

The geometry CSV file defines the position and properties of each seat. Each row in the CSV creates one seat, drawn on the map as a **circle**.

The first row must be a header row naming the columns. Columns can be in any order.

### Required Columns

All eight of these column headers must be present in the file, even when a column's values are left blank. If one is missing, nothing is imported and a message names the missing column.

| Column | Description | Example |
|--------|-------------|---------|
| `location` | Unique seat identifier. Must be filled in and unique within the seat map. | `A1`, `B12`, `AA3` |
| `row` | Row designation. Must be filled in. | `A`, `B`, `AA` |
| `sequence` | Seat number within the row. Must be a whole number of 1 or more. | `1`, `2`, `12` |
| `origin-x` | X coordinate of the **center** of the seat's circle, in pixels from the left edge of the map image. Must be a whole number of 0 or more. | `150` |
| `origin-y` | Y coordinate of the **center** of the seat's circle, in pixels from the top edge of the map image. Must be a whole number of 0 or more. | `300` |
| `width` | **Radius** of the seat's circle in pixels (not its full width). A seat with `width` 10 is drawn 20 pixels across. Must be a whole number of 1 or more. | `10` |
| `height` | Not used when drawing the seat. The column must be present; repeat the `width` value or leave it blank. | `10` |
| `feature` | The seat's feature: `wheelchair`, `removable` or `overflow`, in any mix of upper and lower case. Leave blank for an ordinary seat. Any other value skips the row. See [Wheelchair Seats, Blocks and Overflow](#wheelchair-seats-blocks-and-overflow). | `wheelchair` |

Coordinates are measured in pixels of the uploaded map image at its original size, so a seat at `origin-x` 150, `origin-y` 300 is centered 150 pixels from the left and 300 pixels down from the top of the image.

### Optional Columns

| Column | Description | Example |
|--------|-------------|---------|
| `zone` | Seating zone for [zoned pricing](seat-map-editor.md#seat-zones-and-zoned-pricing) (1--2 letters/digits; defaults to `A`). When the column is absent, re-imports leave existing zones untouched. | `B` |
| `block` | Wheelchair [block](#blocks) code (1--4 letters/digits). Required on an `overflow` seat. When the column is absent, re-imports leave existing block codes untouched; when it is present, a blank value clears the seat's block code. | `W1` |

### Example CSV

```csv
location,row,sequence,origin-x,origin-y,width,height,feature,block
A1,A,1,100,400,10,10,,
A2,A,2,125,400,10,10,overflow,W1
A3,A,3,150,400,10,10,wheelchair,W1
A4,A,4,175,400,10,10,removable,W1
B1,B,1,100,430,10,10,,
B2,B,2,125,430,10,10,,
```

Here each seat is a circle 20 pixels across, and the centers in a row are 25 pixels apart, leaving a 5-pixel gap between neighbors. Seats A2--A4 form block `W1`: A3 is a wheelchair position, A4 a removable seat, and A2 an overflow seat: a wheelchair booked at A3 or A4 holds A2, and a wheelchair booked at A2 holds A3.

!!! tip "Sizing and spacing"
    Because `width` is a radius, two neighboring seats overlap when their centers are closer together than twice the `width`. The [Seat Map Editor](seat-map-editor.md) shows the same value as **Radius** and lets you adjust it, and drag seats into place, after the import.

### What You See After an Import

When the seat map is saved, a message reports how many seats were imported from the file.

| Situation | What happens |
|-----------|--------------|
| A required column header is missing | Nothing is imported and the seat map is not created or changed. The form is shown again with a message naming the missing column(s). |
| The file is empty or cannot be read as a CSV | Nothing is imported and the seat map is not created or changed. The form is shown again with a message. |
| A row has a blank `location`, `row` or `sequence`, an invalid `zone`, `feature` or `block`, an `overflow` seat with no `block`, or a `sequence`, `origin-x`, `origin-y` or `width` that is blank or not a whole number in the allowed range (for example `abc`, `12.5`, or a `sequence` of `0`) | That row is skipped and the rest of the file is imported. If the row's location is already on the seat map, that seat is left as it was. A warning lists each skipped row by its line number in the file (the header row is line 1), with its location and the reason. Only the first 10 skipped rows are listed, followed by a count of the rest. |
| A block has an overflow seat but no wheelchair or removable seat | The rows are imported, and a warning names the block. Every block with an overflow seat needs a dedicated wheelchair position, so add a wheelchair or removable seat to the block, or change the overflow seat's feature, in the file or the [Seat Map Editor](seat-map-editor.md#seat-features-and-blocks). |
| Two rows share a `location` | The later row overwrites the earlier one. |

Fix the listed rows in your file and upload it again from the seat map's edit form; rows that already imported are simply updated.

## How Seat Maps Work

![The public seat selector: the stage, rows of available seats in one color, taken seats grey with an X, a front row of wheelchair-accessible seats, and a legend for Available, Your seats, Taken and Wheelchair accessible](../assets/images/screenshots/setup-seat-map-display.png)

### Capacity

A seat map's **capacity** equals the total number of seats it contains. When a production is assigned this seat map, the production's capacity is automatically set to this count -- you cannot manually override it.

### Seat Inventory

When a new performance is created for a reserved-seating production, Stagemgr automatically creates a **seat assignment** record for every seat in the map. These assignments track which seats are available, held, or sold for each performance.

## Wheelchair Seats, Blocks and Overflow

### Seat Features

Each seat has at most one **feature**, set in the [Seat Map Editor](seat-map-editor.md#seat-features-and-blocks) or by the `feature` column of the geometry CSV:

| Feature | Meaning | What patrons see | What staff see |
|---------|---------|------------------|----------------|
| *(none)* | An ordinary seat | An ordinary seat | An ordinary seat |
| `wheelchair` | A wheelchair position | The wheelchair icon | The wheelchair icon |
| `removable` | A seat that can be taken out to make room for a wheelchair | The wheelchair icon, exactly as for `wheelchair` | The wheelchair icon with a dashed ring while the seat is open |
| `overflow` | A seat that makes room in its block for one more wheelchair: while a wheelchair is booked in the block, the block [gives up one seat](#overflow-holds) for it | The wheelchair icon, exactly as for `wheelchair` | The wheelchair icon with a dotted ring while the seat is open |

A taken or held seat has no ring: it looks like any other taken seat, and hovering over it still names the feature. Wheelchair, removable and overflow seats can all be booked with a wheelchair, and all three offer the wheelchair choice. Any of them can also be sold to a patron who does not use one.

### Blocks

A **block** is a group of seats on one seat map that share a **block code** (1--4 letters or digits, for example `W1`). Blocks matter only where there is an overflow seat: they say which seats are given up when a wheelchair is booked in which positions.

- An overflow seat must have a block code.
- A block with an overflow seat must also have at least one wheelchair or removable seat. The Seat Map Editor refuses to save a map that breaks this rule, and the geometry import warns about it.
- Wheelchair and removable seats do not need a block. One without a block is a wheelchair position with no overflow seats.

### Booking a Wheelchair Space

When a patron or staff member picks a wheelchair, removable or overflow seat, the ticket type dialog offers three choices for that seat: *I am not using a wheelchair* (the default), *I use a wheelchair and will transfer to the seat*, and *I will remain in my wheelchair*. Remaining records a **wheelchair space** on that seat, which puts its block in use (below). Transferring is recorded on the seat, shown to staff and sent to the box office, but holds nothing: for the hold rule that seat is like any other patron's seat. See [Seat Selection](../ticketing/seat-selection.md#wheelchair-seating) for the booking steps, the emails, and how staff change the setting on an existing order.

### Overflow Holds

A block is **in use** for a performance while any of its seats has a wheelchair space on a completed order (Processed or on Hold). A wheelchair space in a shopping cart holds nothing; the hold is placed when the order is completed.

While a block is in use, each overflow seat in it gives up exactly one seat of the block:

- If the overflow seat is free, it is held itself.
- If a patron already has the overflow seat (the wheelchair is in it, or another patron bought it or has it in their cart), that patron keeps it and another seat of the block is held instead: the free seat nearest to it in label order (on a tie, the lower label). Once a seat is held this way it stays held for as long as it is needed. If the overflow seat comes free again (its patron is refunded, reseated or lets their cart lapse), the overflow seat is held itself and the other seat goes back on sale.

So a block always seats one wheelchair fewer than it has wheelchair-capable seats, wherever the wheelchair sits. For example, block `W1` has A-06 and A-07 (`wheelchair`), A-08 (`removable`) and A-09 (`overflow`):

| Wheelchair booked at | Held |
|----------------------|------|
| A-06, A-07 or A-08 | A-09, the overflow seat |
| A-09 | A-08, its neighbor |
| A-06, with A-09 already sold to another patron | A-08, the free seat nearest A-09 |

A held seat:

- shows as taken on every seat map and cannot be sold, from the public order pages or the box office;
- comes off the performance's seats available, and counts as **Held** in [house counts](../house-management/house-counts.md). The production's capacity does not change;
- on staff seat maps, has the hover text "held for a wheelchair in this block".

The hold is released, and the seat goes back on sale, when the block no longer needs it. That happens when the wheelchair booking is:

- refunded or cancelled;
- moved out of the block, or out of the overflow seat, with **Update seating** (Change Seating);
- set to **Transfers** or **Not in use** on the order page's **Wheelchair:** line.

**Change Seating** keeps the wheelchair setting (wheelchair space or transfer) when the patron moves to another wheelchair, removable or overflow seat, and drops it when they move to any other seat. Either way the holds follow: a wheelchair space moved into another block holds a seat of that block instead.

!!! warning "When the block has no free seat to give up"
    If a patron has the overflow seat and every other seat of the block is taken too, the wheelchair booking still goes through, and the [wheelchair alert email](../ticketing/seat-selection.md#wheelchair-seating) lists a seat under **Needs action** with that patron's order number. Reseat that patron with Change Seating; once they are moved, the seat they leave is held.

    The seat listed is the overflow seat itself when a patron not in a wheelchair has it. When the wheelchair is in the overflow seat, it is the nearest seat of the block whose patron is not in a wheelchair; if every other seat of the block is booked with a wheelchair, there is nothing to reseat.

Saving the Seat Map Editor or importing a geometry file recomputes the holds for every performance from today on, so a seat whose feature or block changes is held or released to match.

## Updating a Seat Map

You can edit an existing seat map to:

- Change the **label**
- Upload a new **base image** (replaces the existing one)
- Upload a new **geometry file** (updates seat positions; adds new seats for locations not already in the map)

!!! warning
    Uploading a new geometry file adds or updates seats but does **not** remove existing seats. To remove a seat, use the [seat map editor](seat-map-editor.md). Seats that have been assigned to orders cannot be removed.

### The Seat Map Editor

For day-to-day adjustments, the graphical [**Seat Map Editor**](seat-map-editor.md) is usually faster than re-importing a CSV. Open it from the **Open Seat Map Editor** button on the seat map's detail page to drag seats into position, add or delete seats, resize the markers, and paint pricing zones -- all with an explicit Save.

## Deleting a Seat Map

Only **Administrators** can delete seat maps, and only when the seat map is **not assigned to any production**. If a seat map is in use, you must first remove the seat map assignment from all productions using it.

## Assigning a Seat Map to a Production

Seat maps are assigned to productions during production setup:

1. When creating or editing a production, select a **Venue**
2. Once a venue is selected, the **Seat Map** dropdown shows all seat maps for that venue
3. Select a seat map to enable reserved seating, or leave it blank for general admission

See [General vs Reserved Seating](../productions/general-vs-reserved.md) for more details.

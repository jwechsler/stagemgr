# Seat Map Editor

!!! info "Required Role"
    **Administrator** or **Box Office** can use the seat map editor.

**Navigation:** Options > Building > Venues > [select a venue] > [select a seat map] > **Open Seat Map Editor**

## What Is the Seat Map Editor?

The seat map editor is a graphical tool for editing a seat map directly on top of its base image -- an alternative to re-importing a [geometry CSV file](seat-maps.md#seat-geometry-csv-format). With it you can:

- **Move** seats by dragging them, individually or as a group (e.g., nudge a whole row)
- **Add** new seats by Cmd-clicking (Ctrl-clicking on Windows or Linux) their position on the map
- **Delete** seats that have no sold or held tickets
- **Edit** a seat's row, number, label, zone, feature, block, circle size, and exact X/Y coordinates
- **Paint zones** across many seats at once for [zoned pricing](#seat-zones-and-zoned-pricing)
- **Mark** wheelchair, removable and overflow seats and group them into [blocks](#seat-features-and-blocks)

![The seat map editor showing the toolbar, hints, and the seat map canvas](../assets/images/screenshots/setup-seat-map-editor-overview.png)

!!! warning "Nothing is saved until you press Save"
    All edits happen in a working copy in your browser. The **Save** button writes every pending change in a single all-or-nothing batch. If you leave the page without saving, your changes are discarded (the browser warns you first). This means you can always abandon a bad editing session by simply reloading the page.

## The Toolbar

| Control | Purpose |
|---------|---------|
| **Delete** | Deletes the selected seats (enabled only when seats are selected) |
| **Row** | Shows/edits the row for the selected seats |
| **Number** | Shows/edits the seat number within its row -- editable only when exactly **one** seat is selected |
| **Label** | Shows/edits the seat location label -- editable only when exactly **one** seat is selected |
| **Zone** | Shows/edits the zone for the selected seats |
| **Feature** | Shows/sets the feature for the selected seats: none, `wheelchair`, `removable` or `overflow` |
| **Block** | Shows/edits the wheelchair block code for the selected seats |
| **Radius** | Shows/edits the circle radius (in pixels) for the selected seats |
| **X** / **Y** | Show/set the coordinates of the selected seats -- ideal for aligning a row |
| **Undo** | Reverts the most recent change (also **Ctrl+Z**) |
| **Save** | Writes all pending changes; enabled only when there is something to save |

A red **● unsaved changes** indicator appears whenever the working copy differs from what is saved, and the status area on the right reports the result of each action.

## Selecting Seats

- **Click** a seat to select it
- **Shift-click** to add or remove individual seats from the selection
- **Drag on the background** to rubber-band select a group (e.g., a whole row)
- **Escape** clears the selection

When multiple seats are selected, each property box shows the value they share, or **mult.** when the values differ. The Number and Label boxes are the exceptions -- they are set one seat at a time, so they read **mult.** and lock whenever more than one seat is selected.

![One wheelchair seat selected on the map, drawn with a thick dark outline; the toolbar shows its Row, Number, Label, Zone, Feature (wheelchair), Block (W2), Radius, X and Y](../assets/images/screenshots/setup-seat-map-editor-selection.png)

## Moving and Aligning Seats

Drag any selected seat and the whole selection moves together, keeping relative positions -- this is the easiest way to shift an entire row or section.

For precise alignment, use the **X** and **Y** boxes: select a group of seats, type a value, and press **Enter** (or click away). The value is applied to every selected seat on that axis. To straighten a ragged row, marquee-select it and set **Y** once.

## Editing Seat Properties

Each property box follows the same pattern: type a value, then leave the box -- click a seat, the background, a button or another box, or press **Tab** -- and the value is applied to the seats that were selected while you typed. **Enter** applies it at once. **Escape** reverts the box without changing anything, and clicking into a box and out again without typing changes nothing. An invalid value shows an error and the box goes back to the seats' current value. The **Feature** select is the exception: picking a choice applies it to the selection at once.

| Property | Rules |
|----------|-------|
| **Row** | 1--4 characters, kept exactly as typed. Applies to every selected seat, so you can select a whole row and set it once. |
| **Number** | One seat at a time; whole number of 1 or more |
| **Label** | One seat at a time; must be unique within the seat map |
| **Zone** | 1--2 characters, letters and digits only (e.g., `A`, `B2`) |
| **Feature** | none, `wheelchair`, `removable` or `overflow`. A seat must have a block before it can be marked `overflow`. |
| **Block** | 1--4 characters, letters and digits only (e.g., `W1`). Empty the box and leave it to remove the block; an overflow seat cannot lose its block. |
| **Radius** | Whole number of pixels, 2--99 |
| **X / Y** | Whole number of pixels, 0--9999 |

!!! note "Row, Number and Label are separate"
    Changing a seat's **Row** or **Number** does not change its **Label**, and relabeling a seat does not change its row or number. When you renumber or move a seat to another row, update the label as well so the three stay in step (e.g., row `C`, number `7`, label `C7`).

!!! tip "Sold seats can still be edited"
    Seats with sold or held tickets can be moved, resized, relabeled, and re-zoned -- geometry and zone changes are harmless after a sale, since zones are only checked at sale time. Such seats simply cannot be **deleted**; a padlock marks them, drawn in the middle of the seat when it has no feature mark and as a small badge at the upper right when it does.

## Seat Features and Blocks

Features and blocks mark the wheelchair positions on the map and the overflow seats that make room for them. What each feature means, and how overflow holds work, is explained in [Wheelchair Seats, Blocks and Overflow](seat-maps.md#wheelchair-seats-blocks-and-overflow).

**To set up a wheelchair block:**

1. Select the wheelchair, removable and overflow seats that belong together, type a block code (e.g., `W1`) into the **Block** box, and press **Enter**.
2. Select the wheelchair positions and pick `wheelchair` in the **Feature** select.
3. Select any seats that can be taken out for a wheelchair and pick `removable`.
4. Select the seats to hold while a wheelchair is booked and pick `overflow`.
5. Click **Save**.

Set the block before marking a seat `overflow`; the editor refuses an overflow seat without one. Save also refuses a map with a block that has an overflow seat but no wheelchair or removable seat, and the message names the block.

On the canvas, each marked seat shows its feature, and its block code appears in small text under the circle:

| Feature | Marking on the seat |
|---------|---------------------|
| `wheelchair` | Wheelchair symbol |
| `removable` | Wheelchair symbol inside a dashed ring |
| `overflow` | A bold **O**, the same size as the wheelchair symbol |

Saving recomputes the overflow holds for every performance from today on, so the change takes effect at once on seats already on sale.

## Zoom and Pan

- **Scroll** to zoom (50%--400%), centered on the cursor
- Hold **SPACE** and drag to pan around the map
- A plain drag on the background remains marquee-select

## Adding a Seat

**Cmd-click** (**Ctrl-click** on Windows or Linux) the spot on the map where the seat belongs. The seat appears there at once, centered on the click, and becomes the selection; the status line names it (e.g., "Added seat A17. Edit its details in the toolbar."). Change anything that is not right in the toolbar boxes, as for any selected seat.

The new seat starts with values taken from the seat **nearest to where you clicked**:

| Property | Starting value |
|----------|----------------|
| **Row** | The nearest seat's row (`A` on an empty map) |
| **Number** | The highest seat number in that row, plus one |
| **Label** | Follows the label style of the nearest seat with the next free number (nearest `A-12` gives `A-13`; nearest `LA-01` gives `LA-02`); if that label is already on the map, the number goes up until the label is free |
| **Zone** | The nearest seat's zone (`A` on an empty map) |
| **Feature** | none |
| **Block** | Blank |
| **Radius** | The map's standard size: the radius most seats on the map have (8 on an empty map) |

Cmd-clicking (or Ctrl-clicking) an existing seat selects it rather than adding a seat on top of it, and a Cmd-drag or Ctrl-drag on the background selects a group like a plain drag. **Ctrl+Z** removes a seat you have just added.

!!! info "Performance inventory is created automatically"
    When you Save, newly added seats get a seat assignment record in **every existing performance** of productions using this map -- exactly as the CSV geometry import does. The new seat becomes sellable immediately, and the production's capacity (which equals the seat count) rises by one.

## Deleting Seats

Select one or more seats and click **Delete** (or press the Delete/Backspace key). Deletion is blocked -- for the entire selection -- if any selected seat has sold or held tickets; the error message names the seats in the way. Deleting a seat removes its availability from all performances when you Save.

## Undo

**Ctrl+Z** (or the Undo button) reverts the most recent action -- a drag, an add, a delete, or a property change. One level of undo is kept, and it is cleared when you Save.

## Saving

**Save** submits every pending change as one batch. Either all changes are written or none are -- if any change is rejected (for example, a duplicate label), the save fails with a message and nothing is modified. After a successful save the editor reloads the map, and the Undo history resets.

## Seat Zones and Zoned Pricing

Zones connect the seat map to [ticket class](../productions/ticket-classes.md) pricing. Every seat carries a zone (default `A`), and every ticket class carries a **Zone ID**:

- A ticket class with Zone ID `*` (the default) can be sold into **any** seat
- A ticket class with a specific Zone ID (e.g., `B`) can only be sold into seats whose zone matches

The rule is enforced everywhere -- the public seat selector, the box office, and reseating -- with no override. To price a section differently, give its seats a zone in the editor, then create ticket classes with that Zone ID. Legacy maps and classes keep working untouched: all seats default to zone `A` and all classes default to `*`.

**To paint a zone:** select the seats (a marquee drag grabs a whole section), type the zone into the **Zone** box, and press **Enter** (or click away). In the editor, every seat is filled with its zone's color -- whether or not the map is presented as zoned -- so you can check the zone layout at a glance. Selected seats keep their zone color and get a thick dark outline with a white glow.

The **zone key** under the toolbar lists each zone on the map in order, with its color and the number of seats in it, and keeps up as you paint zones, add or delete seats, and undo. Its last entry explains the **lock**: a padlock marks a seat with sold or held tickets, which cannot be deleted. It is drawn in the middle of the seat when the seat has no feature mark, and as a small dark badge at the upper right when it does.

### Presenting Zones to Patrons and Staff

By default, seating displays outside the editor draw every available seat in the same color. Enable **Present as zoned** on the [seat map form](seat-maps.md) to fill available seats with their zone's color on the public seat selector, the box office seat picker, and the seat map preview, with one legend entry per zone under the live seat maps:

![The public seat selector for a zoned map: available seats filled orange (zone A), purple (zone B), teal (zone C) and red (zone OB), taken seats grey with an X, and a legend with one entry per zone](../assets/images/screenshots/setup-seat-map-zoned-display.png)

Each zone on a map gets a distinct color (up to ten), the same color the editor fills that zone's seats with. The flag is purely visual -- zone matching rules apply whether or not it is enabled. Only available seats take the zone color: your selected seats and taken seats look the same in every zone.

# Printing Tickets

!!! info "Role: Box Office Staff, House Managers"
    Stagemgr's batch printing system allows you to queue and print tickets for multiple orders at once. This is typically used to prepare will-call tickets before a performance.

**Navigation:** Admin > House Management > Batch Print

---

## Overview

The batch printing system generates physical tickets for orders that have been processed but not yet printed. Tickets are sent to a connected ticket printer as a print job. The system supports printing tickets for all performances up through a selected date, making it easy to prepare for upcoming shows.

---

## How Batch Printing Works

![Reports page showing the Print Tickets section with date selector and Print button](../assets/images/screenshots/house-batch-print.png)

The batch printing workflow follows these steps:

1. **Select a ticket printer** and **a date** using the print selectors.
2. **Queue the print job** -- Stagemgr identifies all unfulfilled orders for performances through that date in the venues that print on that printer.
3. **Tickets are generated** and sent to the ticket printer.
4. **Orders are marked** as having been printed.

| Step | What Happens |
|------|-------------|
| Printer selection | Choose the ticket printer; only orders for shows in venues that print on it are included |
| Date selection | Choose the cutoff date; all performances on or before this date are included |
| Job queuing | The system identifies eligible orders (Processed status, not yet printed) |
| Print generation | Ticket data is formatted and sent to the printer service |
| Completion | Print job status is tracked; tickets are produced at the physical printer |

---

## Which Printer Prints

Tickets print on the printer chosen for the show's venue: each order goes to the **Ticket printer** set on its [venue](../setup/venues.md), or to the default printer when the venue has none. This holds for the batch print, for **Fulfill selected**, and for orders printed one at a time.

The Print Tickets report's **Ticket printer** pick list holds only the printers some venue prints on: the printers defined in the ticket printing setup that a venue is set to, then **Default printer**, then **CSV list (no printing)**. Each run prints one printer's tickets, so run one batch per printer when shows are playing in venues that print at different box offices. When there is only one choice, the list is hidden and the batch goes to that printer. When none of the choices can print, the **Print** button is not shown and only **Download** is offered.

Within an order, tickets print in seat order: by row, then by seat number, whatever their ticket class. Tickets without a seat, such as general admission, print after the seated ones.

---

## Getting the List as a File

**Download** queues a spreadsheet file, `ticket_reservations.csv`, listing every reservation for the chosen printer's venues on the chosen date, fulfilled or not, paper or digital. There is one row per order, in will-call order. Like other queued reports, it is generated in the background and you are notified when it is ready to download. Its columns:

| Column | Contents |
|--------|----------|
| Reserved Under | The order's hold-under name when it has one, else the buyer's name, as "Last, F" |
| Performance Code | The performance |
| Tickets | The tickets in the order |
| Seats | For reserved seating, the assigned seats, comma-separated; blank for general admission |
| Order ID | The order number |
| Member ID | The member codes of the memberships that paid for the order |
| First Time | Checked for a first-time buyer |
| Donor | Checked when the patron is a donor |
| Fulfilled | Checked when the order is already fulfilled |
| Digital Ticket | Checked when the order has digital tickets |

Producing the list never changes an order: nothing is printed and nothing is marked Fulfilled, so the list can be requested as often as you like. Use it when a printer is down, or to check the list before printing.

Staff working from the list record each pickup on the order page with **Fulfill without printing**, at any venue. It marks the order Fulfilled and sends nothing to the printer. See [Fulfilling Orders](fulfilling-orders.md#fulfill-without-printing).

- **Print** on a printer that has no print service queues the same list in place of a print job, and fulfills no order. Such a printer is marked **(CSV download)** in the pick list.

### Venues set to CSV list

A venue whose **Ticket printer** is set to **CSV list (no printing)** (see [Venues](../setup/venues.md#ticket-printer)) never prints tickets. It works from the list instead, for example a check-in list at the door. For such a venue:

- **Print** and **Download** both queue the list; no order is fulfilled.
- Staff working from the list mark each order fulfilled by hand: open the order and click **Fulfill without printing**. At such a venue **Fulfill Order** and **Fulfill selected** also mark orders Fulfilled without printing.

Switching a venue to the CSV list is a deliberate change made by an administrator on the venue. When a printer is only down for a while, leave the venue alone and use **Download**.

---

## When a Print Job Fails

Printing runs in the background after you click **Print**, so a failure cannot show up straight away. When a print job to a printer fails, the Reports page shows a red notice above Print Tickets: "Printing to *printer* failed at *time*. Use Download to get the ticket list." The notice stays until a print job to that printer succeeds, or for twelve hours.

The Reports page also checks each printer's print service when it opens, before you click **Print**. When one is not answering, a red notice above Print Tickets says "*printer* is not responding. Use Download to get the ticket list."; when it refuses Stagemgr's password, the notice says it rejected the password and asks an administrator to check its setup. The page itself does not wait for this check: the notices appear a moment after it loads. The check reaches the computer running the print service, not the printer itself, so a printer that is out of paper, jammed or switched off raises no notice.

---

## Using the Print Date Selector

The print date selector determines which performances are included in the batch print job:

- **Today's date**: Prints tickets only for today's performances.
- **Future date**: Prints tickets for all performances from now through the selected date.
- **Multiple performances**: If several performances fall within the date range, tickets for all of them are included in a single print job.

!!! tip
    For a typical day-of-show workflow, set the print date to today to print only tickets for tonight's performance. If you want to prepare for the entire weekend, set the date to Sunday to print tickets for Friday, Saturday, and Sunday shows in one batch.

---

## What Gets Printed

The batch print system includes orders that meet all of the following criteria:

| Criteria | Detail |
|----------|--------|
| Order status | Processed (payment complete) |
| Print status | Not previously printed in a batch job |
| Performance date | On or before the selected print date |
| Order type | Ticket orders (not donations, memberships, or flex pass purchases) |
| Delivery | Box office pickup. [Digital ticket](digital-tickets.md) orders are never printed in a batch; they are fulfilled by scanning at the door |

Only tickets whose class has [Admission](../productions/ticket-classes.md#admission-how-patrons-attend) set to **Digital/Physical** or **Physical Only** are printed:

- **Virtual-only or Other-only orders** (streaming tickets, tablet reservations) are not sent to the printer. They are marked **Fulfilled** as part of the same print run, so they don't stay in Processed status.
- **Mixed orders** print only their Digital/Physical and Physical Only tickets, including add-ons such as drink tickets. Virtual and Other purchases still appear on the printed receipt.

!!! warning
    Orders in Hold status are not included in batch printing because payment has not been completed. If a held order needs tickets printed, it must first be converted to a paid order.

---

## Receipt Icons

Up to three small icons print on the receipt, just right of the RECEIPT banner, so staff can spot a patron who needs special attention when handing over tickets. They appear on the receipt only, never on the patron's tickets.

| Icon | Meaning |
|------|---------|
| Star | The customer is marked **VIP** |
| Heart | The customer has a donor tier for the current or last fiscal year, from LGL. Tiers your administrator excludes (usually the lowest) don't earn the heart; see `littlegreenlight: donor_flag_excluded_tiers` in [Configuration](../developer/configuration.md) |
| Check mark | The order has **notes**. Read them before handing over the tickets |

Icons print in the order shown. A reprint uses the customer's and order's details at the time of the reprint, so an icon can appear or disappear after the first print.

---

## Fulfill-Then-Print Workflow

A common workflow combines batch printing with batch fulfillment:

1. **Print tickets**: Run a batch print job for today's performance.
2. **Organize tickets**: Sort printed tickets alphabetically by patron last name.
3. **Set up will-call**: Arrange tickets at the will-call station.
4. **Fulfill as patrons arrive**: Mark each order as Fulfilled when the patron picks up their tickets. See [Fulfilling Orders](fulfilling-orders.md).

This workflow ensures that:

- All tickets are ready before doors open.
- Will-call is organized and efficient.
- Fulfillment tracking is accurate.

---

## Reprinting Tickets

If tickets need to be reprinted (e.g., printer jam, lost tickets), you can:

1. Navigate to the specific order.
2. Initiate a print for that individual order.
3. The system sends the ticket data to the printer again.

!!! tip
    If a patron reports lost tickets at the door, you can reprint from their order record rather than running a new batch job. This avoids reprinting tickets for all orders.

---

## Printer Setup

The ticket printing system requires a connected thermal ticket printer. Configuration details:

| Setting | Description |
|---------|-------------|
| Printer service | Stagemgr communicates with the tktprint service for print job management |
| Printer connection | The physical printer connects to the tktprint service |
| Print format | Tickets are formatted for standard thermal ticket stock |

!!! warning
    If the printer is offline or disconnected, print jobs will queue but not produce physical tickets. Check the printer connection if tickets are not appearing. The tktprint service status can be verified at its service URL.

!!! note "Venues without a printer"
    A venue that sells only Virtual or Other tickets (for example, streaming-only performances) doesn't need a ticket printer: fulfilling its orders, one at a time or with **Fulfill selected**, marks them Fulfilled without printing. A venue that works from a list rather than printed tickets is set to [CSV list](#venues-set-to-csv-list).

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| No tickets printing, or a "Printing to … failed" notice | Verify the printer is powered on and connected to the tktprint service. To work the door meanwhile, use **Download** for the list of reservations and record pickups with **Fulfill without printing** on each order page |
| Missing orders in print batch | Check that orders are in Processed status and have not already been printed |
| Wrong performance's tickets printed | Verify the print date selector was set to the correct date |
| Partial print job | Check the tktprint service logs for errors; requeue the failed tickets |
| Duplicate tickets | Review whether the batch job was accidentally triggered twice |

---

## Related Pages

- [Fulfilling Orders](fulfilling-orders.md) -- Marking orders as delivered after printing
- [Daily Operations](daily-operations.md) -- Where printing fits in the day-of-show workflow
- [House Counts](house-counts.md) -- Understanding inventory before printing

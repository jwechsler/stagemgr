# System Options

!!! info "Required Role"
    **Administrators** can access all system options. **Box Office** staff can view system options and access Special Offers and Import Data. The System Options page is not available to **Theater Users**.

**Navigation:** Options menu (main navigation)

## Overview

The Options menu provides access to all system-wide configuration. It is organized into two sections:

### Direct Menu Items

| Menu Item | Description | Who Can Access |
|-----------|-------------|---------------|
| **Special Offers** | Create and manage promotional discount codes | Administrator, Box Office |
| **Import data** | Bulk import tools for orders, contacts, and mailing lists | Administrator, Box Office |

### Building Section

| Menu Item | Description | Who Can Access |
|-----------|-------------|---------------|
| **Locations** | Buildings, their addresses and the visit information patrons receive | Administrator; Box Office can view locations and edit their visit information |
| **Venues** | Create and manage physical performance spaces and their ticket printers | Administrator; Box Office can view venues and edit their seat maps |
| **Scanner devices** | Pair and revoke the phones ushers scan digital tickets with | Administrator, Box Office |

### System Config Section

| Menu Item | Description | Who Can Access |
|-----------|-------------|---------------|
| **Administer Users** | Create and manage staff user accounts | Administrator only |
| **Performance Features** | Define special performance tags (e.g., "Opening Night", "ASL Interpreted") | Administrator, Box Office |
| **Default Ticket Classes** | Template ticket classes auto-applied to new productions | Administrator only |
| **Manage Payment Types** | Configure payment methods and their permissions | Administrator only |
| **Service Items** | Define fee templates for orders and exchanges | Administrator, Box Office |
| **Job Queue** | Monitor background job processing (Resque) | Administrator only |

## Where to Find Detailed Documentation

Each system option area has its own documentation page:

- **[Theaters](theaters.md)** -- Creating and configuring theater companies
- **[Venues](venues.md)** -- Creating performance spaces
- **[Seat Maps](seat-maps.md)** -- Reserved seating layouts
- **[Payment Types](payment-types.md)** -- Payment method configuration
- **[Users](users.md)** -- Staff account management
- **[Service Items](../offers/service-items.md)** -- Fee templates
- **[Special Offers](../offers/special-offers.md)** -- Promotional discounts
- **[Default Ticket Classes](../productions/default-ticket-classes.md)** -- Ticket class templates
- **[Performance Features](../offers/special-features.md)** -- Performance tags
- **[Imports](../imports/imports-overview.md)** -- Bulk data import

## System Configuration (server.yml)

Some system-wide settings are configured at the server level rather than through the admin interface. These include:

| Setting | Description |
|---------|-------------|
| **Order expiration** | How many minutes before an in-progress online order expires (default: 8 minutes) |
| **Public sales cutoff** | Minutes before showtime when public online sales close (default: 120 minutes / 2 hours) |
| **Theater user sales cutoff** | Minutes before showtime when third-party/theater user sales close (default: 30 minutes) |
| **Capacity restriction** | When remaining seats fall below this number, all inventory transfers to box office only (default: 9 seats) |
| **Calendar heatmap** | Color-coded availability indicators on the public ticket calendar. `calendar_display.warning_at` (default: 50%) highlights popular performances in yellow; `calendar_display.critical_at` (default: 30%) highlights near-capacity performances in red. See [Calendar Heatmap](../house-management/calendar-heatmap.md) |
| **Frequent attendee threshold** | `report_frequent_customer_at` -- minimum number of attending (Processed/Fulfilled) ticket orders a patron needs to be listed on the House Management Report as a frequent attendee, even without other notable indicators. Leave unset to disable the rule. See [House Management Report](../house-management/house-management-report.md) |
| **Frequent attendee window** | `report_frequent_customer_range_days` -- lookback window in days used for both the frequent-attendee threshold check and the Visits column on the House Management Report. Leave unset to count a patron's full attendance history |
| **Email addresses** | System email addresses for box office, error notifications, flex pass notifications, membership notifications, and supervisor notifications |
| **Payment gateway** | Stripe configuration for credit card processing |
| **MyEmma integration** | Email marketing platform configuration |

These settings are managed by the system administrator and are not editable through the web interface.

# Production Attendees Report

!!! info "Roles: All Users"
    This report is available to all authenticated users under the **Show Reports** permission group.
    Theater Users can export only productions of their own theaters. Email address visibility
    depends on your role (see Email Address Inclusion Rules below).

**Navigation:** Admin Menu > Reports > Production Attendees

---

## Purpose

The Production Attendees report provides a comprehensive export of all ticket buyers for a
specific production, including customer contact information, ticket details, and payment data.
This report is essential for post-show marketing, customer relationship management, and business
analysis.

## Generating the Report

1. Navigate to **Admin Menu > Reports**.
2. In the **Production Attendees** section, search for and select a production using the [production picker](../productions/finding-productions.md#the-production-search-picker).
3. Click **Download**. The report runs as a background job; when it completes you receive an
   email, and the file appears in the **Generated Reports** section at the bottom of the
   Reports page.

## Input Fields

| Field | Required | Description |
|---|---|---|
| **Production** | Yes | Search by name, season, code, or theater. Only productions you have permission to view appear; for a Theater User these are the productions of their own theaters. |

## Report Contents

The CSV includes the following information for each ticket order:

| Column | Description |
|---|---|
| **Customer Information** | Name, address, phone number, and email address |
| **Order Details** | Order ID, date, status, and special offer codes used |
| **Fulfillment** | `fulfilled_via` (`digital`, `paper` or blank) and `fulfilled_at`: how and when the order was fulfilled. See [Digital Tickets](../house-management/digital-tickets.md#seeing-how-an-order-was-fulfilled) |
| **Ticket Information** | Performance code, ticket class, number of tickets and seats |
| **Financial Data** | Order total, revenue (excluding fees), processing fees, and facility fees |
| **Seating** | Seat assignments (for productions with reserved seating) |
| **Email Marketing Status** | Whether the customer has opted into the theater's email list |
| **External ID** | `external_id`: the patron's id in the theater's own system (see below) |

### The `external_id` Column

The `external_id` column carries the value of the patron's **External ID** tag -- the id a
theater keeps for the patron in its own system (see
[Patron Tags](../customers/patron-tags.md)).

- **Theater Users** -- each row carries the External ID kept by the theater of that row's
  production. When the export covers productions of several of your theaters, each row uses
  its own production's theater. The column is blank for a patron who has no External ID tag
  for that theater.
- **Administrators and Box Office** -- the column is blank.

The tag's label is matched whatever its capitals, so `External ID`, `External Id` and
`external id` are all read as the External ID.

## Email Address Inclusion Rules

Email addresses are included in the report based on a combination of your user permissions and
the customer's email opt-in status. This ensures customer privacy is respected while enabling
legitimate marketing use.

### Users Who Receive All Email Addresses

The following roles have full access to all customer email addresses in the report:

- **Administrators** -- full access to all customer email addresses
- **Box Office Staff** -- full access to all customer email addresses
- **Theater Users with resident status** -- full access to all customer email addresses
  for the productions they can export

A Theater User has **resident status** when they belong to at least one **Active** theater
whose class is **Resident Company**, **Co-production** or **Default**. A theater that is
Inactive, or whose class is Visiting Company or Guest Artist, does not give resident status.

### Users With Limited Email Access

- **Theater Users without resident status** -- only receive email addresses for customers
  who have explicitly opted into the theater's email marketing list

### Email Opt-In Status Field

Each record includes an `opted_in_for_email` field:

| Value | Meaning |
|---|---|
| **Y** | Customer has opted into email marketing. Their address is included regardless of the requesting user's permissions. |
| **N** | Customer has not opted in. Their email address is only included for users with full email permissions (Admin, Box Office, Theater Users with resident status). |

## MyEmma Integration

The system integrates with the MyEmma email marketing platform to determine opt-in status:

- If MyEmma is enabled and configured, the system checks against the production's designated
  email group to determine whether each customer has opted in.
- If MyEmma is disabled or not configured, opt-in status defaults to **"N"** for all customers.
- If the production's email group no longer exists in MyEmma, the export still runs and that group counts as having no members.
- If MyEmma cannot be read when the export runs, the file is still made, without complete opt-in information: customers who opted in may show **"N"**, have no email address, or be left out. The email that delivers the file and the **Generated reports** list both carry a warning beside it. Generate the file again later.
- Email addresses are then filtered based on user permissions as described above.

!!! warning "MyEmma Configuration"
    If your theater uses MyEmma for email marketing, make sure the production is associated with
    the correct email group. Otherwise all customers will show as not opted in, and theater users
    without resident status will not see any email addresses in the export.

## Data Privacy

This report contains sensitive customer information and should be handled according to your
organization's data privacy policies. Email addresses are filtered based on both customer consent
(opt-in status) and user authorization levels to protect customer privacy while enabling legitimate
business operations.

!!! note "Theater-Specific Permissions"
    The report respects theater-specific permissions. Users only see data for productions within
    their authorized theaters. A Theater User's export contains orders for productions of
    their own theaters only.

## Typical Use Cases

- **Post-show marketing**: Contact attendees about upcoming productions at the same venue.
- **Customer relationship management**: Build patron profiles using order and attendance data.
- **Business analysis**: Analyze ticket class distribution and revenue patterns per customer.
- **Email list building**: Export opted-in customers to your email marketing platform.

## Related Pages

- [Reports Overview](reports-overview.md)
- [Production Sales By Performance](production-sales.md)
- [TRG Exports](trg-exports.md)

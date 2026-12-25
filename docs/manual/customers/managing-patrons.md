# Managing Patrons

!!! info "Role: Box Office, Administrators; Theater Users for their own patrons"
    Patron records (called "Addresses" in Stagemgr) are the foundation of customer management. Every ticket buyer, donor, member, and comp recipient has an address record. Theater users work with the patrons of their own theaters only; see [What Theater Users See](#what-theater-users-see).

**Navigation:** Admin > Addresses

---

## Searching for Patrons

![Customer list showing names, emails, visit counts, with search and Merge Selected button](../assets/images/screenshots/customers-list.png)

Stagemgr provides an autocomplete search that appears throughout the system wherever a patron needs to be selected (order creation, reports, etc.).

| Search Behavior | Detail |
|----------------|--------|
| Format | Type "First Last" to search |
| Results | Up to 15 matches returned |
| Member tag | Active members display a **[MEMBER]** badge next to their name |
| Recent activity | Results include recent productions the patron attended |
| Matching | Searches against `search_name` and `last_first_name` indexed fields |

!!! tip
    Typing at least three characters triggers the autocomplete dropdown. If you do not see the patron you expect, try searching by last name only or by email address from the full Addresses index page.

For a theater user, the search and the Addresses list contain only
[their own patrons](#what-theater-users-see), and the recent productions shown
beside a result are those of their own theaters.

---

## Creating a New Patron Record

!!! info "Role: Box Office, Administrators"
    Theater users have no **New address** button. Their patrons are created by placing an order.

1. Navigate to **Admin > Addresses**.
2. Click **New address**.
3. Fill in the required and optional fields (see table below).
4. Click **Save Customer**.

### Patron Fields

| Field | Required | Description |
|-------|----------|-------------|
| Full Name | Yes | The patron's complete name as it should appear on correspondence |
| First Name | Auto | Parsed automatically from Full Name |
| Last Name | Auto | Parsed automatically from Full Name |
| Email | No | Validated for proper format; used for order confirmations and communications |
| Phone | No | Contact phone number |
| Line 1 | No | Street address, line 1 |
| Line 2 | No | Street address, line 2 (apartment, suite, etc.) |
| City | No | City |
| State | No | State or province |
| Zipcode | No | Postal code |
| VIP | No | Boolean flag marking the patron as a VIP for special handling |
| Placeholder | No | Boolean flag indicating this is a non-buyer record (e.g., guest names, will-call pickups) |
| Photo | No | Upload a patron photo; image variants are generated automatically for different display sizes |

!!! warning
    The **Full Name** field is the only required field. However, an **email address** is strongly recommended for any patron who will receive order confirmations, membership communications, or broadcast emails. Email format is validated on save.

---

## Editing a Patron Record

1. Navigate to **Admin > Addresses** and search for the patron.
2. Click the patron's name to open their record.
3. Click **Edit** and change any fields as needed.
4. Click **Save Customer**.

A theater user can edit their own patrons in the same way. On the edit form
they see and change only the tags that belong to their own theaters (see
[Patron Tags](patron-tags.md#who-sees-which-tags)).

---

## VIP and Placeholder Flags

- **VIP**: Marks a patron for special treatment. VIP status appears in house management reports and can be used to flag donors, board members, or other important guests.
- **Placeholder**: Indicates that the record is not a real buyer. Placeholder records are excluded from broadcast emails and certain reports. Use these for generic entries like "Will Call Guest" or test orders.

---

## Photo Upload

Each patron record supports a photo attachment. Uploaded images are processed into multiple size variants for use in different views (thumbnails, profile displays, etc.). To upload:

1. Open the patron's record for editing.
2. Click the photo upload area or **Choose File**.
3. Select an image file and save the record.

The photo is sent with the rest of the form when you save. The web server's
request size limit applies to the whole form: 10 MB in the Nginx configuration
shipped with Stagemgr (`client_max_body_size`).

---

## Shared Address Records Across Theaters

Address records in Stagemgr are **shared across all theaters** in the system. A single patron record is used regardless of which theater they purchase tickets from. This means:

- A patron who buys tickets at multiple venues has one unified record.
- Tags, memberships, and flex passes can be scoped to specific theaters while the core address data remains shared.
- Merging duplicate records consolidates activity across all theaters.

!!! tip
    Because address records are shared, be careful when editing patron information. Changes affect the patron's record across every theater in the system.

---

## What Theater Users See

Theater users work with their own patrons, and see a narrower view of each
one than box office staff and administrators.

**Their patrons** are the people who have:

- a ticket order or a donation order at one of the theaters the user is
  associated with, whatever the order's status; or
- a tag that belongs to one of those theaters.

A theater counts even when it is inactive. Buying a flex pass or a membership
does not by itself make someone a theater's patron.

The customer list, the customer page, the edit form and the patron search in
order entry contain only these patrons. Any other patron's page is refused.

- **Customer list**: there is no **New address** button and no **Merge
  Selected** button. The **Visits** column counts visits at the theater
  user's own theaters only.
- **Notes column** (customer list): an active member shows as
  **Member [Offer Name]**, the membership offer's name as plain text, instead
  of the linked member code. Flex pass codes are not shown.
- **Customer page**: there is no **Active Memberships** box and no **Active
  Flex Passes** box. Donor tier labels are shown only to theater users who
  belong to the default theater. The tag list shows the tags that belong to
  the theater user's own theaters (see
  [Patron Tags](patron-tags.md#who-sees-which-tags)). **Productions Attended**
  lists only productions at the theater user's own theaters, and **Order
  History** lists only ticket orders and donation orders at those theaters.
- **Email addresses** are shown on screen, on the customer list and the
  customer page. Whether email addresses are included in a theater user's
  exports depends on the theaters they belong to; see
  [User Roles & Permissions](../getting-started/user-roles.md#resident-status).

---

## Deleting Patron Records

Patron records that have finalized orders (Processed, Fulfilled, or Unclaimed) **cannot be deleted**. This protects order history and financial records. Only records with no associated finalized orders may be removed.

!!! warning
    Before attempting to delete a patron record, check their order history. If the patron has any completed transactions, the system will prevent deletion. Consider marking the record as a Placeholder instead if you need to deactivate it.

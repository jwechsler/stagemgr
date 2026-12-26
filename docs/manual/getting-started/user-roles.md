# User Roles & Permissions

Stagemgr uses a three-tier role system. Every staff user is assigned exactly one role, which determines what they can see and do in the system. Roles are set when creating a user account under **Options > Administer Users**.

## Role Overview

| Role | Internal Name | Access Level |
|------|--------------|-------------|
| **Administrator** | Administrator | Full access to all features and all theaters |
| **Box Office** | Box Office | Day-to-day operations across all active theaters |
| **Theater User** | Producer | Limited access scoped to assigned theaters only |

Each user has exactly one role, chosen from the **Role** drop-down on the user form. Theater Users must be assigned to one or more specific theaters to see any data.

Every admin page requires signing in. When a session expires, the next page you open sends you to the login page and returns you to that page after you log in.

### Administrator

Administrators have unrestricted access to every feature in Stagemgr. This role is intended for system managers who need to:

- Create, edit, and delete theaters, productions, and all related records
- Manage staff user accounts
- Configure system-wide settings (default ticket classes, payment types)
- Run the Little Green Light sync, including the re-link that follows a merge started from the LGL Sync page
- Delete orders and seat maps
- Manage membership offers
- Access all reports, including Customer Data Mining
- Refund donation orders

### Box Office

Box Office staff can handle all day-to-day ticketing and customer operations across all active theaters. This role is intended for front-of-house staff who need to:

- Create and manage all order types (ticket, donation, flex pass, membership)
- Process payments, exchanges, refunds, and order splits
- Create and edit productions and performances
- Manage ticket classes, special offers, and performance features
- Fulfill and unclaim orders
- Create and edit patron records, and merge duplicate patron records
- Access box office reports, house management reports, and reconciliation reports
- Import data (mailing cards, bulk orders, external contacts, etc.)
- Create and manage seat maps and service items
- Pair and revoke scanner devices

**Box Office staff cannot:**

- Delete theaters, productions, seat maps, or orders
- Manage user accounts
- Create or edit venues and locations
- Manage payment types
- Configure system-wide settings (default ticket classes)
- Access Customer Data Mining report
- Refund donation orders

### Theater User

Theater Users have the most restricted access, limited to theaters they are explicitly assigned to. This role is intended for visiting companies, guest artists, and external producers who need to:

- View their assigned theaters and those theaters' productions and performances
- Create and manage ticket orders for their theaters' productions and performances
- View ticket orders for their theaters' productions and donation orders credited to one of their theaters
- View and edit the records of their own patrons (see [Theater Users' Patrons](#theater-users-patrons))
- Add notes to orders, resend confirmations, and set wheelchair use on a seat
- View basic reports (Production Sales By Performance, Royalty Report, Production Attendees, Donor export) for their own productions and theaters
- Place hold orders (with allowed payment types)

**Theater Users cannot:**

- View or manage data from other theaters. An order, patron or production of another theater is refused in the same way as one that does not exist.
- View flex pass or membership orders, pass codes, or pass holders
- Process exchanges, refunds, or order splits
- Cancel orders, except an order still on hold or being processed for one of their own productions in **Season Seating** status
- Fulfill or print orders, or run house management operations
- Create patron records directly, or merge patron records
- Create or edit theaters, productions or performances
- Manage ticket classes, special offers, or pricing
- Access box office, reconciliation, or membership reports, or the TRGArts exports
- Import data

#### Theater Users' Patrons

A Theater User works with their own theaters' patrons only. A person is a theater's patron when they have a ticket or donation order at that theater (whatever the order's status) or a tag belonging to that theater. Buying a flex pass or membership does not make someone a theater's patron.

- The **Customers** list, the patron page, the patron edit form, and the patron lookup in order entry contain only these patrons.
- There is no **New address** button for Theater Users. Their patrons are created by placing an order.
- On a patron's record they see, add, change and remove only the tags belonging to their own theaters, including each theater's **External ID** tag. Tags labeled **LGL ID**, **LGL Review** and **LGL Lapsed** are shown to Administrators and Box Office staff only.
- Productions attended and order history list only their own theaters' productions and orders.
- Donor tier labels on the patron page are shown only to Theater Users assigned to the default theater.

#### Resident Status

A Theater User has **resident status** when they are assigned to an **active** theater whose class is **Resident Company**, **Co-production** or **Default**. Resident status allows **patron email addresses in the files they export and download**. Theater Users without resident status receive exports without email addresses, except that patrons who opted in to the email list keep their email address in the Production Attendees export and the audience cohort exports.

Email addresses shown on screen do not depend on resident status: any user who can open a patron's record sees the address on it.

## Permissions by Feature Area

### Theaters & Productions

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View theaters | All | All active | Assigned only |
| View productions and performances | All | All | Own theaters |
| Create/edit theater | Yes | Yes | No |
| Delete theater | Yes | No | No |
| Create/edit production | Yes | Yes | No |
| Delete production | Yes | No | No |
| Create/edit performance | Yes | Yes | No |
| Duplicate performance | Yes | Yes | No |
| Delete performance | Yes | Yes | No |

### Orders

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| Create ticket order | Yes | Yes | Own productions only |
| View ticket and donation orders | All | All | Own theaters |
| View flex pass and membership orders | All | All | No |
| Edit/update orders | Yes | Yes | Own unfinished ticket orders; notes and wheelchair use |
| Hold orders | Yes | Yes | Allowed payment types only |
| Process payments | Yes | Yes | Limited |
| Fulfill/unclaim orders | Yes | Yes | No |
| Exchange orders | Yes | Yes | No |
| Refund ticket orders | Yes | Yes | No |
| Refund donation orders | Yes | No | No |
| Split orders | Yes | Yes | No |
| Convert to donation | Yes | Yes | No |
| Cancel orders | Yes | Yes | Own held or processing orders in Season Seating status only |
| Delete orders | Yes | No | No |
| Resend confirmation | Yes | Yes | Own theaters |
| Reprint tickets | Yes | Yes | No |

### Customers

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View patrons | All | All | Own theaters' patrons |
| Create patrons | Yes | Yes | By placing an order |
| Edit patrons | Yes | Yes | Own theaters' patrons |
| Email addresses on screen | Yes | Yes | Own theaters' patrons |
| Email addresses in exports | Yes | Yes | Resident status only* |
| Merge duplicates | Yes | Yes | No |
| Manage tags | Yes | Yes | Own theaters' tags |
| External ID tag | All theaters | All theaters | Own theaters |
| LGL ID, LGL Review, LGL Lapsed tags | Yes | Yes | No |
| Donor tier labels | Yes | Yes | Default theater's users only |
| Pass codes and pass holders | Yes | Yes | No** |

*Without resident status, the Production Attendees export and the audience cohort exports still include the email addresses of patrons who opted in to the email list. See [Resident Status](#resident-status).

**The edit form of an unfinished order (New, Hold or Processing) at a Theater User's own theater shows the pass code that was entered on it.

### Reports

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| Production Sales By Performance | Yes | Yes | Own productions |
| Royalty Report | Yes | Yes | Own productions |
| Production Attendees | Yes | Yes | Own productions |
| Donor export | Yes | Yes | Own theaters |
| TRGArts Production Export | Yes | Yes | No |
| TRGArts Export by Performance Date | Yes | Yes | No |
| Donation Totals | Yes | Yes | No |
| Membership Usage | Yes | Yes | No |
| Membership Orders | Yes | Yes | No |
| FlexPass Sales | Yes | Yes | No |
| FlexPass Patron Report | Yes | Yes | No |
| House Management Seating Report | Yes | Yes | No |
| Weekly Box Office | Yes | Yes | No |
| Print Tickets | Yes | Yes | No |
| Daily Receipts | Yes | Yes | No |
| Mine Customer Data | Yes | No | No |

The **Generated reports** list on the Reports page shows only the files you generated yourself, and a generated file can be downloaded only by the user who generated it.

### System Configuration

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| Manage users | Yes | No | No |
| Manage payment types | Yes | No | No |
| Default ticket classes | Yes | No | No |
| Special offers | Yes | Yes | No |
| Performance features | Yes | Yes | No |
| Service items | Yes | Yes | No |
| Venues and locations | Yes | No | No |
| Scanner devices | Yes | Yes | No |
| Seat maps (create/edit) | Yes | Yes | No |
| Seat maps (delete) | Yes | No | No |
| Import data | Yes | Yes | No |
| View system options | Yes | Yes | No |
| Manage system options | Yes | No | No |

## Theater Assignment

Theater Users must be assigned to one or more theaters to have any access. Administrators and Box Office staff automatically see all active theaters; theater assignment does not apply to them.

To assign theaters to a Theater User, go to **Options > Administer Users**, edit the user, and select the theaters under **Associated Theaters**. The list appears only when the **Role** is Theater user.

## Data Visibility Rules

The role system affects what data users can see:

- **Theater Users** see only orders, productions, performances, and patron records associated with their assigned theaters.
- **Box Office and Administrators** see data across all active theaters.
- **Patron email addresses in exports** depend on role, resident status and email opt-in (see [Resident Status](#resident-status) and [Customers](../customers/managing-patrons.md) for details).
- **Reports** are filtered by role -- some reports are only visible to Box Office and above, and Customer Data Mining is Administrator-only.

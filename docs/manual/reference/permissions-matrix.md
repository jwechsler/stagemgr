# Permissions Matrix

!!! info "Reference"
    Complete permissions reference organized by feature area. Each user has exactly one role. An Administrator can do everything Box Office staff can; a Theater User works only with the records of their own theaters.

## Role Hierarchy

Stagemgr has three roles:

| Role | Description |
|------|-------------|
| **Theater User** | External theater staff with limited access to their own theater's data |
| **Box Office** | Internal staff with full day-to-day operational access |
| **Administrator** | Full system access including configuration and destructive operations |

!!! note "Resident Status"
    A Theater User has **resident status** when they are assigned to an **active** theater whose class is **Resident Company**, **Co-production** or **Default**. Resident status allows patron email addresses in the files they export and download. All other Theater User restrictions still apply.

!!! note "Own Theaters Only"
    Wherever this page says "own theaters", a Theater User who asks for a record of another theater is refused in the same way as for a record that does not exist.

## Theaters and Venues

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View theaters | Yes | Yes | Own theaters only |
| Create/edit theaters | Yes | Yes | -- |
| Mark a theater's sales as recorded externally | Yes | Yes | -- |
| Delete theaters | Yes | -- | -- |
| View venues and locations | Yes | Yes | -- |
| Create/edit venues and locations | Yes | -- | -- |
| Pair and revoke scanner devices | Yes | Yes | -- |
| Create/edit seat maps | Yes | Yes | -- |
| Delete seat maps | Yes | -- | -- |

## Productions

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View productions | Yes | Yes | Own theaters only |
| Global Productions list (top menu) | Yes | Yes | Own theaters only |
| Production search picker (reports, imports, analysis) | Yes | Yes | Own theaters only |
| Create productions | Yes | Yes | -- |
| Edit productions | Yes | Yes | -- |
| Duplicate productions | Yes | Yes | -- |
| Delete productions | Yes | -- | -- |
| Send sample email (confirmation and follow-up message fields) | Yes | Yes | -- |
| Auto-complete production search | Yes | Yes | Own theaters only |

## Festivals

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View festivals | Yes | Yes | Own theaters' member productions only |
| Create/edit festivals | Yes | Yes | -- |
| Assign productions to a festival | Yes | Yes | -- |
| Delete festivals | Yes | -- | -- |
| Festival groups in report/analysis pickers | Yes | Yes | Own theaters' members only |

## Performances

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View performances | Yes | Yes | Own theaters only |
| Seating quickview | Yes | Yes | Own theaters only |
| Create performances | Yes | Yes | -- |
| Edit performances | Yes | Yes | -- |
| Duplicate performances | Yes | Yes | -- |
| Delete performances | Yes | Yes | -- |
| Release held seats | Yes | Yes | -- |
| Email attendees (broadcast) | Yes | Yes | -- |

## Ticket Classes and Allocations

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View ticket class allocations | Yes | Yes | Yes (backend classes) |
| Manage ticket classes | Yes | Yes | -- |
| Manage default ticket classes | Yes | -- | -- |
| Manage resourced ticket classes | Yes | -- | -- |
| Enable a resourced class on a performance | Yes | Yes | -- |

## Orders

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View ticket orders | Yes | Yes | Own theaters' productions only |
| Visits column in the orders list | All theaters | All theaters | Visits at own theaters only |
| Create ticket orders | Yes | Yes | Own productions and performances only |
| Edit/update ticket orders | Yes | Yes | Own theaters' unfinished orders |
| Cancel orders | Yes | Yes | Own theaters' held or processing orders in Season Seating status only |
| Refund orders | Yes | Yes | -- |
| Refund donation orders | Yes | -- | -- |
| Delete orders | Yes | -- | -- |
| Exchange tickets | Yes | Yes | -- |
| Add to order | Yes | Yes | -- |
| Split orders | Yes | Yes | -- |
| Convert to donation | Yes | Yes | -- |
| Hold orders | Yes | Yes | Allowed payment types only |
| Mark unclaimed | Yes | Yes | -- |
| Resend confirmation | Yes | Yes | Own theaters only |
| Fulfill orders | Yes | Yes | -- |
| Print or reprint tickets | Yes | Yes | -- |
| Sell past performances | Yes | Yes | -- |
| Order anytime | Yes | Yes | -- |
| Process season seating orders | Yes | Yes | -- |
| Prehold season seating | Yes | Yes | Yes |
| Update order notes | Yes | Yes | Own theaters only |
| Set wheelchair use | Yes | Yes | Own theaters only |
| Swipe card payment | Yes | Yes | -- |
| Modify service items | Yes | Yes | -- |

## Donations, Flex Passes, and Memberships

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View donation orders | Yes | Yes | Donations credited to own theaters (read only) |
| Create/edit donation orders | Yes | Yes | -- |
| Refund/delete donation orders | Yes | -- | -- |
| View/create/edit flex pass orders | Yes | Yes | -- |
| Cancel/fulfill flex pass orders | Yes | Yes | -- |
| Delete flex pass orders | Yes | -- | -- |
| View flex pass offers | Yes | Yes | Offers restricted to "Only" one of own theaters |
| Manage flex pass offers | Yes | Yes | -- |
| View pass codes and pass holders | Yes | Yes | --* |
| View/create membership orders | Yes | Yes | -- |
| View/manage memberships list (Passes > Memberships) | Yes | Yes | -- |
| Issue library pass memberships | Yes | Yes | -- |
| Cancel/reactivate/fulfill memberships | Yes | Yes | -- |
| Delete membership orders | Yes | -- | -- |
| View membership offers | Yes | Yes | -- |
| Manage membership offers (full) | Yes | -- | -- |

*The edit form of an unfinished order (New, Hold or Processing) at a Theater User's own theater shows the pass code that was entered on it.

## Customers

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View customers | Yes | Yes (all) | Own theaters' patrons* |
| Create customers (**New address**) | Yes | Yes | -- (created by placing an order) |
| Edit customers | Yes | Yes | Own theaters' patrons |
| Email addresses on screen | Yes | Yes | Own theaters' patrons |
| Email addresses in exports and downloads | Yes | Yes | Resident status only** |
| Merge customer records (**Merge Selected**, Merge customers page) | Yes | Yes | -- |
| LGL re-link and re-sync after a merge started from the LGL Sync page | Yes | -- | -- |
| Auto-complete customer search | Yes | Yes | Own theaters' patrons |
| View, add, change and remove tags | Yes | Yes | Own theaters' tags only |
| External ID tag | All theaters | All theaters | Own theaters only |
| LGL ID, LGL Review and LGL Lapsed tags | Yes | Yes | -- |
| Tag label suggestions | All | All | Labels in use at own theaters |
| View member codes and Active Memberships | Yes | Yes | -- |
| View Active Flex Passes and pass codes | Yes | Yes | -- |
| View donor tiers on customer page | Yes | Yes | Default theater's users only |
| View productions attended at all theaters | Yes | Yes | -- (own theaters' productions) |
| LGL Sync page | Yes | -- | -- |

*A Theater User's patrons are the people with a ticket or donation order at one of their theaters (any order status) or a tag belonging to one of their theaters. Buying a flex pass or membership does not make someone a theater's patron.

**Without resident status, the Production Attendees export and the audience cohort exports still include the email addresses of patrons who opted in to the email list.

## Special Offers and Features

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| Manage special offers | Yes | Yes | -- |
| Manage special features | Yes | Yes | -- |
| Manage service item templates | Yes | Yes | -- |

## Reports

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| View reports page | Yes | Yes | Yes (limited) |
| Generated reports list | Own files only | Own files only | Own files only |
| Download a generated file | Own files only | Own files only | Own files only |
| Box office reports (including TRGArts exports) | Yes | Yes | -- |
| House management reports | Yes | Yes | -- |
| Membership reports | Yes | Yes | -- |
| Reconciliation reports | Yes | Yes | -- |
| Production Sales By Performance, Royalty Report, Production Attendees | Yes | Yes | Own productions only |
| Donor export | Yes | Yes | Own theaters only |
| Fulfill donations report | Yes | -- | -- |
| Customer data mining | Yes | -- | -- |

## Analysis

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| Access analysis section | Yes | -- | Yes (own theaters) |
| Search all productions | Yes | -- | Own theaters only |
| Search group shortcuts (season/theater) | Yes | -- | Own theaters only |
| Run rate of sales analysis | Yes | -- | Yes (own theaters) |
| Revenue projection and extensions | Yes | -- | Yes (own theaters) |
| Run ticket revenue analysis | Yes | -- | Yes (own theaters) |
| View dynamic pricing lift | Yes | -- | Yes (own theaters) |
| Run advance sales analysis | Yes | -- | Yes (own theaters) |
| Theater picker in advance sales | All theaters | -- | Own theaters only |
| Expected on Upcoming House Counts | Yes | -- | Yes (own theaters) |
| Export an audience cohort | Yes | -- | Yes (own theaters) |
| Export a facility-wide cohort | Yes | -- | -- |

## Imports, System Configuration, and Payments

| Action | Administrator | Box Office | Theater User |
|--------|:---:|:---:|:---:|
| Access import operations | Yes | Yes | -- |
| View system options | Yes | Yes | -- |
| Manage system options | Yes | -- | -- |
| View/confirm credit card payments | Yes | Yes | -- |
| Manage payment types | Yes | -- | -- |
| Manage users | Yes | -- | -- |

# Email Configuration

!!! info "Required Role"
    Email configuration is managed at the server level by **system administrators**. The MyEmma group ID on each theater is automatically managed but can be viewed by **Administrators** and **Box Office** staff.

## Overview

Stagemgr sends several types of automated emails as part of order processing and patron communication:

- **Ticket confirmation emails** -- Sent when a ticket order is processed
- **Follow-up emails** -- Sent after a performance date
- **Flex pass receipts** -- Sent when a flex pass order is processed
- **Membership receipts** -- Sent when a membership order is processed
- **Donation receipts** -- Sent when a donation order is processed
- **Performance broadcast emails** -- Sent manually by staff to all attendees of a specific performance
- **Report delivery emails** -- CSV report exports sent to the requesting staff member
- **Account inactivity warnings** -- Sent to a staff user a month before their unused account is deactivated (see [Automatic Deactivation](users.md#automatic-deactivation))

## System Email Addresses

The following email addresses are configured at the server level and used as sender addresses for automated emails:

| Address | Purpose |
|---------|---------|
| **Box Office** | Default "from" address for most patron-facing emails; also receives the alert when a fulfilled order is refunded |
| **Online Errors** | Receives notifications about online order processing errors |
| **Flex Pass Notifications** | Receives notifications about flex pass activity |
| **Membership Notifications** | Receives notifications about membership activity |
| **Supervisor Notifications** | Receives high-priority system notifications, including the alert when a fulfilled order is refunded |
| **Wheelchair Conversion Notifications** | Receives an alert for each order that requests a wheelchair: a wheelchair special request on general admission, or a seat booked for a [wheelchair user](../ticketing/seat-selection.md#wheelchair-seating) on reserved seating, whether the patron remains in their wheelchair or transfers to the seat. For reserved seating the alert lists the overflow seats held and any that need a patron reseated. When no address is set, no alert is sent. |
| **Software Address** | System administrative emails |

These addresses are configured in the server configuration file and cannot be changed through the admin interface. Contact your system administrator to modify them.

## MyEmma Integration

Stagemgr integrates with the **MyEmma** email marketing platform to manage attendee mailing lists. When enabled, this integration provides:

### Automatic Group Creation

- When a new **theater** is created, Stagemgr automatically creates a MyEmma group named "[Theater Name] Attendee"
- The group ID is stored on the theater record in the **MyEmma attendee group** field
- When configured, new **productions** can also create corresponding MyEmma groups

### Attendee Sync

When a patron purchases tickets and opts into the email list, Stagemgr automatically adds them to the appropriate MyEmma group for that theater's attendees. This keeps your email marketing lists in sync with actual ticket buyers.

### Email Opt-In Status

Patron email addresses are filtered based on MyEmma opt-in status:

- Reports include an `opted_in_for_email` field ("Y" or "N")
- **Administrators** and **Box Office** staff see all email addresses regardless of opt-in status
- **Theater Users with resident status** (see [User Roles & Permissions](../getting-started/user-roles.md#resident-status)) receive all email addresses in the files they export
- **Other Theater Users** receive email addresses only for patrons who have opted in, in the Production Attendees export and the audience cohort exports; their Donor export has no email addresses

If MyEmma is disabled or not configured, opt-in status defaults to "N" for all patrons.

### Configuration

MyEmma integration is configured at the server level:

| Setting | Description |
|---------|-------------|
| `create_production_groups` | Whether to automatically create MyEmma groups for new productions |
| `create_theater_groups` | Whether to automatically create MyEmma groups for new theaters |

When MyEmma is disabled, all email marketing features are skipped silently -- order processing and patron management continue normally.

## Email Suppression via Payment Types

Certain automated emails can be suppressed for specific payment types. For example, you might want to skip sending a confirmation email for complimentary orders. This is configured through **Order Task Suppressions** on each payment type.

See [Payment Types](payment-types.md) for details on configuring email suppression.

## Production-Specific Email Content

Each production can include custom messages in confirmation and follow-up emails:

- **Additional Confirmation Message** -- Added to the ticket confirmation email
- **Additional Follow-Up Message** -- Added to the post-performance follow-up email

Both fields support Markdown formatting. Click **Send sample email** in the field's **Email preview** header on the production edit page to send yourself a preview of how the message appears, unsaved edits included.

See [Email Templates](../advanced/email-templates.md) for details on customizing email content.

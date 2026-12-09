# Email Templates

!!! info "Required Role"
    **Administrator** or **Box Office** can customize production email messages and send sample previews.

**Navigation:** Theaters > [Theater Name] > [Production Name] > Edit

## Overview

Every production in Stagemgr can include custom messages in two types of automated patron emails: the **confirmation email** sent when an order is placed, and the **follow-up email** sent after the performance. These messages are configured on the production edit page and support Markdown formatting for rich content.

## Confirmation Email Message

The confirmation email is sent automatically when a patron's ticket order is processed. It includes standard order details (performance date, seats, total) plus your custom message.

### Configuring the Message

1. Navigate to the production edit page
2. Locate the **Additional Confirmation Message** text area
3. Enter your custom message content
4. Click **Update Production** to save

The message you enter is inserted into the confirmation email template below the order details and above the standard footer. It appears in every confirmation email for this production.

### Common Uses

- Information that applies to this production only, such as a different entrance for this run
- Pre-show dining partnerships for this production
- Content warnings or audience advisories
- Links to digital programs or cast information

Directions, parking, accessibility, dining and other information about the building belong in the [visit information blocks](../setup/locations.md#visit-information-blocks) of the venue's location, which are sent with every confirmation and reminder for performances there.

## Follow-Up Email Message

The follow-up email is sent after a performance date has passed. It thanks patrons for attending and can include your custom message.

### Configuring the Message

1. Navigate to the production edit page
2. Locate the **Additional follow up message** text area
3. Enter your custom message content
4. Click **Update Production** to save

### Common Uses

- Survey links for audience feedback
- Upcoming show announcements and cross-promotion
- Social media sharing requests
- Donation appeals
- Information about the next production in the season

## Markdown Formatting

Both message fields support **Markdown** syntax, which is rendered as formatted HTML in the email. This allows you to include rich content without writing HTML. The editor's toolbar inserts this syntax for you, and its preview shows the result as you type; see [Formatted Text Fields](../getting-started/formatted-text.md).

| Markdown Syntax | Result |
|-----------------|--------|
| `**bold text**` | **bold text** |
| `*italic text*` | *italic text* |
| `[Link text](https://example.com)` | Clickable link |
| `- Item one` | Bulleted list |
| `1. First item` | Numbered list |
| `## Heading` | Section heading |

!!! tip "Keep It Simple"
    Email clients vary in their HTML rendering. Stick to basic formatting -- bold, italic, links, and lists -- for the most consistent results across email clients.

## Sample Email Preview

You can preview exactly what patrons will see by sending yourself a **sample email** before the production goes on sale or before saving changes.

### How to Send a Sample

1. Navigate to the production edit page
2. Enter or modify the message in the confirmation or follow-up field
3. Click **Send sample email** at the right-hand end of that field's **Email preview** header. Hover over the button to see which email it sends
4. A confirmation dialog shows the email address the sample will be sent to (your admin account email)
5. Confirm the send -- the button briefly shows "Sending…" while the email is delivered
6. Check your inbox -- the sample arrives within a few seconds

Sending a sample never opens or closes the editor: the **Email preview (click to edit)** part of the header does that.

!!! note "Unsaved Changes Are Included"
    The sample email uses your **current form values**, not the last saved version. You do not need to save the production first. This lets you iterate on the message and preview multiple drafts without saving.

### What the Sample Email Contains

| Element | Value |
|---------|-------|
| **Recipient** | Your admin account email address |
| **Production name** | Current value from the Name field on the form |
| **Confirmation/follow-up message** | Current value from the text area (even if unsaved) |
| **Patron name** | "Sample Customer" |
| **Performance date** | One week from today at 7:30 PM |
| **Number of tickets** | 2 tickets |
| **Ticket price** | $35.00 General Admission |
| **Total charge** | $70.00 |

### Key Behaviors

- The page **does not reload** when you send a sample -- any other form edits are preserved
- No data is permanently created -- temporary records are built to render the email and then cleaned up
- Markdown formatting is rendered in the sample, so you can verify links, bold text, and lists
- You can send multiple samples in a row to compare different versions

!!! warning "Sample Button Availability"
    On the production form the sample buttons only appear for productions that have already been saved. They are not available on the New Production form. Create the production first, then use the edit page to preview emails.

### Samples Elsewhere

The same **Send sample email** button appears on every other email-only text field:

| Field | Email sent |
|-------|------------|
| Ticket class, default ticket class and resourced ticket class **Purchase Email Annotation** | Ticket confirmation (a default or resourced class is previewed on a sample production) |
| Performance **Custom Email** (special feature email text) | Ticket confirmation, with the performance's checked special features |
| Special feature **Custom Email** | Ticket confirmation for a sample performance with that feature |
| Membership offer **Confirmation Email Text** | Membership confirmation (member code `TW-SAMPLE`) |
| Email Attendees **Message Body** | The attendee email, exactly as one attendee would get it |

Each uses the form's unsaved values and is sent only to you. The attendee sample never goes to the performance's ticket holders.

## Email Template Workflow

A recommended workflow for setting up production emails:

1. **Create the production** with basic information
2. **Write the confirmation message** with venue instructions and pre-show details
3. **Send a sample confirmation email** to yourself and review it
4. **Adjust and resend** until the message looks right
5. **Write the follow-up message** with survey links and upcoming show info
6. **Send a sample follow-up email** to yourself and review it
7. **Save the production** once both messages are finalized
8. **Check again after saving** by sending one more sample to confirm the saved version is correct

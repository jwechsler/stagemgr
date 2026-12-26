# Patron Tags

!!! info "Role: Box Office, Administrators; Theater Users for their own theaters' tags"
    Patron tags allow you to attach custom key-value metadata to any address record. Tags are scoped by theater, so each venue can maintain its own tagging system independently.

**Navigation:** Admin > Addresses > [Select Patron] > Edit

---

## What Are Patron Tags?

Tags are flexible labels you can attach to patron records to store supplemental information that does not fit into the standard address fields. Each tag consists of three components:

| Component | Description |
|-----------|-------------|
| Tag Label | The name or category of the tag (e.g., "Donor Level", "External ID"). The **Tag** field on the edit form |
| Tag Value | The value assigned to the patron for that label (e.g., "Gold", "CRM-48291"). The **Value** field |
| Theater | The theater this tag belongs to; tags are scoped per theater. The **Visibility** field |

A patron can have multiple tags, including multiple tags with the same label (e.g., an External ID for each of several theaters).

---

## Adding Tags to a Patron

1. Navigate to **Admin > Addresses** and find the patron.
2. Open the patron's record and click **Edit**.
3. Click **add tag**.
4. Enter the label under **Tag** and the value under **Value**. As you type a
   label, labels already in use are suggested; a theater user is offered the
   labels in use at their own theaters.
5. Under **Visibility**, select the theater the tag belongs to. Box office
   staff and administrators choose from every active theater; a theater user
   chooses from their own active theaters.
6. Click **Save Customer**.

!!! tip
    Use consistent naming conventions for tag labels across your staff. For example, always use "Donor Level" rather than mixing "Donor Level", "DonorLevel", and "Donor Tier" for the same concept.

---

## Theater Scoping

Tags are scoped to individual theaters, meaning:

- A tag created under Theater A belongs to Theater A.
- The same patron can have different tags for different theaters.
- In the tag list on the patron's page, a tag's label is followed by its theater's name in brackets, except for tags of the default theater and of co-production theaters.

This is useful for multi-venue organizations where each theater tracks different patron attributes.

### Who Sees Which Tags

| Role | Tags they see, add, change and remove |
|------|----------------------------------------|
| Administrator, Box Office | Every tag on every patron |
| Theater User | Only the tags that belong to the theaters they are associated with, including those theaters' `External ID` tags. Never the `LGL ID`, `LGL Review` and `LGL Lapsed` tags |

For a theater user, the tag list on the patron's page and the tag rows on the
edit form contain only their own theaters' tags. A patron's other tags stay on
the record untouched when the theater user saves the form. A tag that a
theater user enters for a theater they are not associated with, or with one of
the three LGL labels, is not saved; the rest of the form is saved as usual.

A tag that belongs to one of a theater user's theaters also makes that person
one of the theater's patrons (see
[What Theater Users See](managing-patrons.md#what-theater-users-see)).

---

## The External ID Tag

`External ID` is the patron's id in a theater's own system, such as its CRM or
fundraising database. Each External ID is tied to a theater through the tag's
**Visibility**, so a patron can carry one External ID for each theater, and
each theater's users see only their own.

- Box office staff and administrators see and edit every theater's External
  IDs. Theater users see and edit the External IDs of their own theaters.
- The [External Contact Data Import](../imports/external-contacts-import.md)
  writes the tag for the theater chosen for the import and matches later
  imports by it.
- In a file a theater user exports, the external id column carries the
  External ID kept by the theater the export is about. See
  [TRG Exports](../reports/trg-exports.md) and
  [Production Attendees](../reports/production-attendees.md).
- In exports the label is matched whatever its capitals: `external id` and
  `External ID` are the same tag.

---

## Staff-Only Labels

Three labels are written by the Little Green Light donor sync (see
[Little Green Light Sync](lgl-sync.md)) and are for box office staff and
administrators only:

| Tag Label | Holds |
|-----------|-------|
| `LGL ID` | The patron's constituent id in Little Green Light |
| `LGL Review` | Why the patron needs a person to reconcile them with Little Green Light |
| `LGL Lapsed` | `LYBUNT` or `SYBUNT`, from the patron's gift history |

Theater users do not see tags with these labels, are not offered them as
suggestions and cannot save a tag with one of them. This applies to users of
the default theater as well.

---

## Common Uses for Tags

| Tag Label | Example Values | Purpose |
|-----------|---------------|---------|
| Donor Level | Bronze, Silver, Gold, Platinum | Track giving tiers for house management and VIP treatment |
| External ID | CRM-48291, SF-1042 | Link patron records to external CRM or fundraising systems |
| VIP Designation | Board Member, Press, Artist Guest | Identify special guests beyond the basic VIP flag |
| Seating Preference | Aisle, Front Row, Accessible | Record seating preferences for house management |
| Comp Reason | Reviewer, Staff Family, Sponsor | Document why a patron receives complimentary tickets |
| Communication Pref | No Mail, Email Only | Track patron communication preferences |
| Membership Tier | Individual, Family, Patron Circle | Record membership levels from external membership systems |

---

## Editing and Removing Tags

To edit an existing tag:

1. Open the patron's record and click **Edit**.
2. Locate the tag among the tag rows.
3. Modify the **Tag**, **Visibility** or **Value** as needed.
4. Click **Save Customer**.

To remove a tag, click **remove** on its row and save.

---

## Tags vs. VIP Flag

The VIP boolean flag on a patron record is a simple on/off indicator. Tags provide much richer categorization:

| Feature | VIP Flag | Patron Tags |
|---------|----------|-------------|
| Data type | Boolean (yes/no) | Key-value pair (any text) |
| Theater scope | Global across all theaters | Scoped per theater |
| Multiple values | No (single flag) | Yes (unlimited tags) |
| Searchable | Yes (filter by VIP) | Varies by report |
| Use case | Quick VIP identification | Detailed categorization |

!!! warning
    Tags are informational metadata. They do not automatically trigger any system behavior such as discounts, priority seating, or email segmentation. Staff must manually consult tags during house management and patron interactions.

---

## Best Practices

- **Standardize labels**: Agree on a consistent set of tag labels across your team to keep data clean.
- **Review periodically**: Tags like "Donor Level" may need annual updates after fundraising campaigns.
- **Use theater scoping intentionally**: Only scope tags to a specific theater when the information is truly theater-specific. For organization-wide attributes, pick one primary theater or use a consistent convention.
- **Document your tags**: Maintain an internal reference list of approved tag labels and their expected values so all staff use them consistently.

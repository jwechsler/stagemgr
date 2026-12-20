# Donor Levels Import (LGL)

!!! info "Required Role"
    **Administrator** or **Box Office** can run a donor levels import from the
    Imports page. The nightly import is set up in Stagemgr's configuration, by
    whoever maintains it.

**Navigation:** Options > Imports > Donor Levels Import

## Purpose

This import sets each customer's **donor tiers** (the current and previous
fiscal year) from the giving levels Little Green Light (LGL) calculates. Box
office and house management staff then see a patron's giving level alongside
their ticketing record, on the customer page and in the House Management
report.

The import runs in two ways, with the same file and the same rules:

1. **Automatically every night**, from a saved report in LGL.
2. **By hand**, by uploading the report on **Options > Imports**.

---

## The Nightly Import

Each night at 5:30 AM Stagemgr downloads the saved report from LGL and imports
it. It runs whenever the report link is configured, whether or not
[LGL sync](../customers/lgl-sync.md) is turned on.

### Setting It Up

1. **Build the report in LGL.** Create a constituent export that includes the
   columns `External constituent ID`, `LGL Constituent ID`,
   `TG Tier Last Fiscal` and `TG Tier This Fiscal`. Other columns, such as `First Name`, `Last Name`,
   `Pref. Email` and `Address 1` / `Address 2` / `Address 3`, may be included;
   Stagemgr ignores them and carries them through to the result file
   untouched. Make the report cover **every** constituent with a giving
   level (see [How It Works](#how-it-works)).
2. **Create a permanent link** for the saved report in LGL.
3. **Give the link to whoever maintains Stagemgr's configuration**, who
   stores it as `littlegreenlight.donor_tier_report_url`; see
   [Little Green Light sync](../developer/configuration.md#little-green-light-sync).
   If opening the link asks for an LGL login, they also store an LGL web user
   name and password as `LGL_USER` and `LGL_PASSWORD`.

The results are emailed to the Stagemgr user whose email is the
supervisor-notifications address. The
[LGL Sync status page](../customers/lgl-sync.md#donor-tiers) shows whether the
report is on, who receives the results, and when the report was last
downloaded and imported. Its **Fetch donor levels now** button runs the
download and import straight away.

!!! note "When the download fails"
    If Stagemgr cannot download the report (a wrong link, a rejected login, or
    a file without the three required columns), nothing is imported and every
    customer keeps their current tiers. The **Last report download** time on
    the LGL Sync page stops advancing; tell your administrator.

---

## Uploading by Hand

On **Options > Imports**, choose **Donor Levels Import** and upload the CSV
exported from the same LGL report. There is no theater or production to
select. The upload follows exactly the same rules as the nightly import,
including clearing the tiers of customers who are not in the file.

## Required CSV Headers

| Header | Description |
|--------|-------------|
| `External constituent ID` | The Stagemgr customer number. LGL sync keeps this set on every linked constituent |
| `TG Tier Last Fiscal` | Donor tier for the previous fiscal year |
| `TG Tier This Fiscal` | Donor tier for the current fiscal year |

An optional `LGL Constituent ID` column (the constituent's LGL id) lets a row
whose `External constituent ID` is blank or matches no customer be matched
through the customer's LGL ID tag; see [How It Works](#how-it-works).

Header names are matched regardless of capitals, but the spaces must be
there. If any of the three required headers is missing, the import stops before changing
anything; the Imports page shows `Error: Missing required column` and the
name of every missing column.

---

## How It Works

- **Matching is by customer number, then by LGL id.** A row's
  `External constituent ID` must be a Stagemgr customer number. When it is
  blank or matches no customer, the row's `LGL Constituent ID` is matched
  against the customers' LGL ID tags. A customer number whose LGL id is on no
  customer is an error; an `External constituent ID` that is not a number is
  an error and the LGL id is not tried. Names and emails in the file are never
  used to find a customer.
- **The import only sets tiers.** The import itself never creates, merges or
  renames customers, and never changes any other field.
- **Rows it cannot place go to LGL sync's matching.** A row is unplaced when
  its `External constituent ID` is blank or matches no customer, and no
  customer carries its LGL ID tag. When [LGL sync](../customers/lgl-sync.md) is
  on, these rows' LGL ids are handed to its matching after the file loads.
  Matching links the constituent to an existing customer with the same email
  and last name (and then sets its External constituent ID in LGL), or flags
  an [LGL Review](../customers/lgl-sync.md#the-lgl-review-tag) when several
  customers match. It never creates a customer: constituents not yet in
  Stagemgr stay as they are. A linked constituent's tiers load on the next
  nightly import. Donors (and spouses, below) that matching cannot place are
  listed under **Donors with no customer** on the
  [LGL Sync page](../customers/lgl-sync.md#the-sync-status-page), with the
  reason, so they can be fixed in LGL.
- **Spouses share the donor's level.** When [LGL sync](../customers/lgl-sync.md)
  is on, the import reads the LGL record of every donor in the file with a
  level and gives the donor's two tiers to the customer of each spouse linked
  to it in LGL (a **Spouse/Partner** relationship to another constituent), so
  staff greet either of them properly, whoever makes the reservation. A
  spouse who has a row of their own keeps their own tiers. When two donors
  name the same spouse, the first in the file wins. A spouse entered only as
  a name on the donor's LGL record is ignored. A spouse with no Stagemgr
  customer goes to matching with the unplaced rows and, if matching cannot
  place them either, is listed on the LGL Sync page. Spouse links are read
  from LGL in one pass, which adds about fifteen seconds to the import.
- **Organisations are not synced.** The file has no organisation column, so
  the import recognises an organisation by its LGL id once LGL matching has
  seen it: from the second nightly run on, a row with a blank
  `External constituent ID` whose LGL id matching found to be an organisation
  is skipped, counted as an organisation, and not sent to matching again.
  Matching re-checks each organisation about once a month.
- **Blank tier cells clear the tier.** A matched row with an empty
  `TG Tier This Fiscal` leaves that customer with no current-year tier.
- **The file is the complete list of current donors.** After the whole file
  has loaded, every customer who has a tier but is neither in the file nor
  given one as a spouse has both tiers cleared. If Stagemgr cannot finish
  reading the spouses from LGL (an LGL error or its request limit), nobody's
  tiers are cleared that run, and the summary and email say
  `spouse levels not checked`.

!!! warning "Upload complete files only"
    Because customers missing from the file lose their tiers, uploading a
    partial file (one fund, one campaign, a filtered list) clears everyone
    else. If that happens, run the import again with the complete report; the
    tiers come back.

---

## Result File

When some rows could not be applied, Stagemgr writes a result file
(`donor_import_results_<your-file-name>.csv`) listing only the rows that have
an entry in the `Error` column, with the file's own columns plus `Error`. When
no row has an error, there is no result file. See
[Result File](imports-overview.md#result-file) for the naming rules.

| Row | `Error` |
|---|---|
| `External constituent ID` is not a number | `External constituent ID is not a number` |
| No customer has that number, and no customer carries the row's LGL ID tag | `No customer with this External constituent ID` |
| Blank or unmatched customer number, and several customers carry the row's LGL ID tag | `LGL Constituent ID is on customers 123, 456: merge them` |
| Blank or unmatched customer number, no customer carries the LGL ID tag, and the constituent has an LGL Review naming several customers | `LGL Review: LGL constituent 900110 matches customers 123 and 456: merge them in Stagemgr, then Re-sync` |
| The customer could not be saved | The reason it failed |

Merging the named customers on the
[Merge customers page](../customers/merging-duplicates.md#the-merge-customers-page)
and then clicking **Re-sync** lets the next import match the row.

Matched rows (including those matched by LGL id), organisation rows, and
rows with a blank `External constituent ID` whose LGL id is on no customer
(constituents not yet in Stagemgr, and organisations matching has not seen
yet) are counted but not listed, unless the LGL id is waiting on an LGL Review
like the one above.

### Completion Email

When an import changes or finds something, Stagemgr emails the person who
uploaded the file (for the nightly import, the supervisor-notifications
user). An import whose rows were all unchanged, with nothing else to report,
sends no email: every count other than constituents in the file, unchanged
rows and unchanged spouses is zero. The email gives the
file name and its counts: constituents in the file, customer records updated
and update errors, then unchanged rows, rows without an
`External constituent ID`, organisations (not synced), rows matched by
`LGL Constituent ID`, unlinked LGL
constituents sent to LGL matching, spouses given their partner's donor level,
spouses unchanged,
and customers cleared because they were not in the file (or, when the spouses
could not be checked, a line saying absent customers were not cleared). When there is a result file it is attached; otherwise the email says no
rows had errors.

The Imports page shows a summary line for each run, for example:

```text
Donor levels: 1250 rows; updated 40, unchanged 1150, cleared 3, matched by LGL ID 12, no id 43, organisations (not synced) 4, errors 2; sent 5 to LGL matching; spouses given their partner's level: updated 3, unchanged 20; cleared 6 absent customers
```

| Count | Meaning |
|---|---|
| updated | Matched customers whose tiers changed |
| unchanged | Matched customers whose tiers were already correct |
| cleared | Matched customers whose row had both tiers blank |
| matched by LGL ID | Rows whose `External constituent ID` is blank or matches no customer, matched through a customer's LGL ID tag (also counted as updated, unchanged or cleared) |
| no id | Rows with a blank `External constituent ID` that no LGL ID tag resolved, other than known organisations |
| organisations (not synced) | Rows with a blank `External constituent ID` whose LGL id LGL matching found to be an organisation; skipped and not sent to matching |
| errors | Rows with an entry in the Error column: a number that matches no customer and whose LGL id is on no customer, an id that is not a number, an LGL id on several customers, an LGL id waiting on an LGL Review merge, or a row that could not be saved |
| sent to LGL matching | Distinct LGL ids from rows no customer could be found for, and from spouses with no customer, handed to LGL sync's matching (0 when LGL sync is off) |
| spouses given their partner's level | Customers of linked spouses with no row of their own who were given the donor's tiers: updated (tiers changed) and unchanged (already correct). In their place, `spouse levels not checked: LGL error; absent customers were not cleared` when the spouses could not be read from LGL |
| absent customers | Customers with a tier who were neither in the file nor given one as a spouse, and had both tiers cleared |

---

## Where Donor Tiers Appear

| Feature | Usage |
|---------|-------|
| **Customer page** | Two labels above the tag list: the previous fiscal year's tier in yellow and the current fiscal year's in green, each shown only when that tier is set |
| **[House Management Report](../house-management/house-management-report.md)** | The donor level appears beside the patron's name, and donors are listed even when nothing else would include them |

---

## Example CSV

```csv
External constituent ID,LGL Constituent ID,First Name,Last Name,Pref. Email,TG Tier Last Fiscal,TG Tier This Fiscal
4523,900101,Jane,Smith,jane@example.com,Gold,Platinum
7810,900102,Michael,Chen,mchen@example.com,,Silver
3302,900103,Sarah,Johnson,sarah@example.com,,
,900104,Ana,Lopez,ana@example.com,Silver,Gold
,900105,,Example Foundation,grants@example.org,Gold,Gold
```

In this example:

- Customer 4523 (Jane Smith) gets Gold last year and Platinum this year.
- Customer 7810 (Michael Chen) has no tier last year and Silver this year.
- Customer 3302 (Sarah Johnson) has both tiers cleared.
- Ana Lopez has no customer number in LGL; the customer tagged LGL ID 900104
  gets Silver last year and Gold this year.
- Example Foundation is an organisation with no customer number. The first
  night it appears it is counted as a row without an id and sent to LGL
  matching, which links nothing and remembers it as an organisation. From the
  next night on it is counted as an organisation (not synced) and not sent
  to matching. It is never listed in the result file.
- If Jane Smith's LGL record links a Spouse/Partner who has a Stagemgr
  customer but no row of their own, that customer also gets Gold and Platinum.
- Every other customer who has a tier has both tiers cleared, because they
  are not in the file.

---

## Best Practices

1. **Keep the LGL report complete.** It must list every constituent who has a
   giving level. Do not add filters that leave donors out, or those donors
   lose their tiers in Stagemgr the next night.

2. **Check the LGL Sync page.** The **Last report download** and
   **Last donor levels import** rows show whether the nightly import is
   running. If the dates stop advancing, tell your administrator.

3. **Read the completion email.** It arrives when an import changed or found
   something; a night with nothing to report sends none. When it
   reports update errors, open the attached result file. A row with no
   matching customer usually means the constituent's
   `External constituent ID` in LGL is wrong; correct it in LGL.

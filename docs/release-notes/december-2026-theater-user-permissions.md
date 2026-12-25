Hi all,

This one is about who sees what. I've set down one rule for our theater users, the logins we give to visiting companies and producers: **a theater user works with their own theaters' productions, orders and patrons, and with nothing else.**

For box office and administrators almost nothing changes. There are four things to know, and they're first. The rest is what producers will notice, so you know what to say when they ask.

————————

## Box office and administrators

* **One Role drop-down on the user form.** Every login has exactly one role: **Theater user**, **Box office user** or **Administrator**. The **Associated Theaters** list shows only when the role is Theater user, because that's the only role it applies to.
* **Box Office can merge patrons.** **Merge Selected** on the patron list, and the Merge customers page behind it, are for Box Office as well as administrators. The Little Green Light side stays with administrators: the LGL Sync page, its review list, and the re-link that follows a merge started there.
* **Generated reports are yours alone.** The **Generated reports** list at the bottom of the Reports page shows the files you generated, and a file can be downloaded only by the person who generated it, while signed in. The email with the file attached goes to that person too. To share a report, send the file yourself. The imports page works the same way for the files you uploaded.
* **Uploads travel with the form.** The CSV on an import, a production image, a festival image and a patron photo are sent when you save the form. Our web server takes up to 10 MB for the whole form, file included. If an import file is bigger than that, split it into smaller imports.

Two small ones: every admin page asks you to sign in, and when a session has timed out you land on the login page and then go straight back to the page you wanted. And files you export in the TRG layout carry the Stagemgr patron id in both **ClientPatronID** and **StagemgrPatronID**.

Everything else about what Box Office and Administrator can do is as it was.

————————

## What theater users will notice

**Orders**

* **They see ticket orders for their own productions and donations credited to one of their theaters.** Flex pass and membership orders are not in their list. An order number from another theater gets the same answer as a number that doesn't exist.
* **They can still place and hold orders** for their own productions and performances, update an order's notes, resend a confirmation and set wheelchair use. Hold still depends on the payment type.
* **Exchanges, refunds, fulfilling and printing are ours.** So is canceling, with one exception: during Season Seating they can cancel an order of theirs that is still on hold or being processed.
* **The Visits column counts visits at their own theaters.**

**Patrons**

* **Their patron list is their patrons.** That means anyone with a ticket or donation order at one of their theaters, or a tag that belongs to one of their theaters. The patron page, the edit form and the patron lookup in order entry all work from the same list. Buying a flex pass or a membership doesn't put someone on it.
* **No New address button and no Merge Selected.** A producer adds a patron by placing an order for them.
* **A patron's page shows their part of the story:** orders and productions attended at their own theaters. The Active Memberships and Active Flex Passes boxes are not shown to them. Donor tier labels are shown only to users who belong to our own (default) theater.
* **Email addresses are on screen** for the patrons they can open, as before.

**Tags**

* **They see, add, change and remove their own theaters' tags.** A patron's other tags stay on the record, untouched, when they save.
* **External ID belongs to each theater.** A patron can carry one External ID per theater, and a theater's users see and edit their own. The External Contact Data import writes it for the theater chosen on the import form.
* **LGL ID, LGL Review and LGL Lapsed are for box office and administrators,** whichever theater the user belongs to.

**Reports and exports**

* **Four reports:** Production Sales By Performance, Royalty Report, Production Attendees and Donor export, each for their own productions or theaters. The TRGArts exports are box office reports.
* **Email addresses in a file depend on resident status.** A theater user has it when they belong to an active theater whose class is Resident Company, Co-production or Default. With it, their exports include patron email addresses. Without it the email column is blank, except that Production Attendees and the audience cohort exports keep the addresses of patrons who opted in to the email list.
* **The external id in their files is their own theater's.** In Production Attendees each row carries the External ID kept by the theater of that row's production; in the Donor export and the cohort exports it's in **ClientPatronID**. The tag is matched whatever its capitals, so "External ID" and "external id" are the same tag. For us the Production Attendees external id column is blank.
* **Analysis** takes their own productions and theaters as the current show and as comparisons. They can export an audience cohort for their own production; facility-wide cohorts are for administrators.

**Pass offers**

* **They see the offers restricted to "Only" one of their theaters,** read-only. House-wide and "All but" offers are not in their list.
* **Pass codes and pass holders are for box office and administrators.** The one place a theater user sees a code is the edit form of an unfinished order at their own theater, which shows the code that was typed in.

They also see only their own theaters, productions, performances and seating quickviews, a festival page lists only their own member productions, and the System Options page is for staff.

————————

## What to tell producers

* **"I can't find a patron."** Their list holds people who have ordered from or donated to their company, or who carry one of their tags. Someone new is added by placing an order for them.
* **"I can't open that order."** They see ticket and donation orders for their own company. Pass and membership orders, exchanges, refunds and printing come to the box office.
* **"There are no emails in my export."** That goes by the class and status of the theater on their login (see resident status above). If you think a company's class is wrong, tell an administrator; it's set on the theater.
* **"Where's the report my colleague ran?"** Each person sees and downloads their own files. Ask the colleague to send it, or run it again.
* **"What's this External ID?"** It's their own system's id for the patron. They can fill it in on the patron's edit form, under **add tag**, and it comes back in their exports.
* **"I can't upload my file."** Check the size: 10 MB for the whole form.

As always, the manual has the details: Getting Started > User Roles & Permissions, and Reference > Permissions Matrix.

Jeremy

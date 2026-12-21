Hi all,

This one is still about Dead Outlaw. The last release taught the emails that the Biograph exists. This one teaches the ticket printers.

————————

## Tickets print where the show is

**Before:** there was one ticket printer, ours, and every print job went to it. Fulfill a Dead Outlaw order and the tickets would have come out on Belmont while the patron stood at the Biograph. Magical! No, wait.. Bad!

**Now:** each venue has a **Ticket printer** setting (Options > Building > Venues, administrators only). I set up the printers themselves on the server; the venue just picks one. Fulfill Order, Fulfill Selected and Reprint all send the tickets to the printer for the box office the show is in. Nobody chooses a printer at the moment of printing through those buttons.

**Print Tickets** on the Reports page now has a **Ticket printer** pick list, and prints one box office's tickets at a time. That's on purpose: somebody should be standing at the printer when a stack of tickets comes out of it because we are skilled professionals.

————————

## When the printer is down

It will be, some night. So there's now a way to keep the line moving.

* **Download**, next to Print, gets you the **ticket reservations** list for that box office and day: every reservation, already fulfilled or not, in will-call order, with the seats for reserved seating. It arrives like any other report. It does not fulfill anything, so it's safe to click whenever you like.
* **Fulfill without printing** is a new button on the order page, next to Fulfill Order. It marks the order Fulfilled and prints nothing, for when you've checked someone in off the list.
* **The Reports page tells you when a printer isn't answering.** It checks when the page opens and puts a red notice under the pick list. Another notice appears if a print job fails after you've sent it, and clears itself the next time that printer prints. Neither can see a paper jam or an empty tray. It knows the computer, not the printer.
* **A venue can be set to "CSV list (no printing)"** instead of a printer, for a room that only ever works from a check-in list. Nothing prints for it, and Fulfill Order just marks the order. This is for off-site venues like Cervantes Institute.

I also tarted up the output list itself, which was ancient. The headers are in English, the yes/no columns are check marks, and two columns are gone: a "profile" code that not even I could read, and one that for longer than I'd like to admit has been printing `#<TicketOrder::ActiveRecord_Relation…>` on every row. Nobody complained, which tells you how often it was opened.  This was actually code left over from our first year at Wit, where we printed labels for each envelope and put pre-printed tickets in them like Neandrathals.

————————

## A scanner phone belongs to a door

**Before:** a paired usher phone would admit any ticket for a show starting around then, in any room. With two rooms playing at once, a ticket for one scanned green at the other's door.

**Now:** each scanner device can be given a venue (Options > Building > Scanner devices). A ticket for another room gets "Ticket is for another venue" and the room it's actually for. A device left on **All venues** behaves as before, and changing a phone's venue doesn't unpair it.  This is for use for a house manager doing multiple admissions to difference spaces after curtain. Since we aren’t going to be using this at Theater Wit in the forseeable future, it’s mainly me being paranoid about the future.

————————

## The Options menu has a Building section

Locations, Venues and Scanner devices now live together under **Options > Building**. Administrators set up locations and venues. Box office staff can look at them, and can add and manage scanner devices.

————————

## The account page adds it up for you

**Before:** the page you land on after logging in showed a week of daily sales and a chart of net sales by week. To know what a show had made so far, you added up the bars.

**Now:** under the chart there's a **Net Sales to Date** table: one line per show with its net so far (sales less processing fees), a total, and the date it runs through. It covers the same shows as the chart, and it includes the current week, which the chart leaves out until the week is over. Each company sees its own shows; we see ours.

The dollar columns on that page also line up on the right now, the way money should.

————————

## The donors Stagemgr couldn't find

**Before:** every morning the "Donor levels import complete" email told me that 2 rows had no customer and 2 had been sent off to matching. Every morning. It never said who. They turned out to be two donors LGL had no email or address for, so Stagemgr had nothing to match them on, and no page anywhere named them.

**Now:** the LGL Sync page (Options > System Config > LGL Sync) has a **Donors with no customer** list, under LGL Review. Each row has the donor's name, a link to their record in LGL, and the reason. Click the name and you land on our customer list already searched for that person. The fix happens in LGL: add an email that matches the customer, or type the customer's number into External constituent ID. The row drops off after the next import. Stagemgr never creates a customer from this list; it only tells you who is missing.

Also: **organisations in LGL are no longer synced at all.** Foundations don't buy tickets :)

————————

## Donor levels follow spouses

**Before:** a donor level lived on one customer record. If the gift was in one partner's name and the other partner made the reservation, the house report showed an ordinary patron and we greeted them like one.

**Now:** when two people are linked as Spouse/Partner in LGL, the nightly import gives the donor's level to the partner's customer record too. It has to be a real link between two LGL records; a spouse who is only a name typed on the donor's record doesn't count, because there's nobody to give the level to. If both partners are donors in their own right, each keeps their own level. A partner with no customer record shows up on the **Donors with no customer** list like anyone else.

And the email itself got quieter. "Donor levels import complete" now only arrives when the import actually did or found something. A night where every row was unchanged sends nothing, which should be most nights.

————————

## Imports stop caring how you capitalize

**Before:** I uploaded the designer comps for Dead Outlaw previews as a bulk order: five performances, seventeen seats each. Every row came back "Seats do not match tickets in order (17 required)". Seventeen seats listed, seventeen required. The column was headed `seating` instead of `Seating`, so the importer never saw a single seat.

**Now:** every import on the Imports page reads its headers without caring about capitals or stray spaces. If a column it needs really is missing, the file is refused before anything is imported, and the Status column names every missing column. All of the imports say it the same way.

The two oldest imports, TRG and mailing cards, were rebuilt to work like bulk orders: one bad row no longer stops the file halfway, and each run gives you a result file with an Error column.

While in there I found that a mailing card with no email could overwrite the name and address of some unrelated customer who also had no email on file. It doesn't any more.

————————

## Behind the scenes

The health check I run on the server now knows about ticket printers: it tells me when a venue points at a printer that doesn't exist, and nags me about any printer we talk to without encryption, which at the moment is all of them. That's next. Geeky details on request.

As always, the manual has the details: House Management > Printing Tickets.

Jeremy

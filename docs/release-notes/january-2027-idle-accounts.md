Hi all,

First release of 2027, and it's mostly tidying. Much tidying around plugging vulnerabilities in the code, so this touches a number of spots but shouldn’t change much that’s visible to the non-hacking populatin. One new rule about logins nobody uses, one change to who does what, and a handful of fixes.

————————

## Logins nobody uses now switch themselves off

**Before:** a login stayed live until one of us remembered to turn it off. We have logins for people who left years ago. 

**Why:** I’m not sure that our theater users are that security minded, password wise, and I’d prefer to deactivate accounts that aren’t being used rather than keep them open FOREVER…

**Now:**

* **A login nobody signs in to for 12 months is set to Inactive.** A month before that, the person gets an email with the date and a link. Signing in at any point before the date keeps the account, and that's all they have to do.
* **Nobody is switched off without the month's notice,** even if their login has been sitting unused for five years.
* **Administrators are exempt.** That means it's still on us to switch off an administrator's login when someone leaves.
* **To bring one back,** an administrator edits the user and sets Status to **Active**.

The first morning after this goes out, every long-dormant login gets its warning at once. So expect a few "is this email real?" questions from producers this week. It's real. They sign in, or they let it lapse.

————————

## Donation refunds and deleting a theater are administrator jobs

Refunding a donation, including **Mark fully refunded** on the review banner, and deleting a theater are for administrators. Box office: if a donor needs money back, send it to me.

The **Cancel Order** and **Fulfill Order** links on an order page now show only when you can do that to the order in front of you for Theater Producers. For box office and administrators they're where they always were.

————————

## Other Bug Fixes

* **Tickets print in seat order.** An order with more than one ticket class (say two adults and two students) came out of the printer grouped by class, so the seats were shuffled. Now it's by row, then seat number, whatever the class. General admission tickets print after the seated ones when there are both in a print job.
* **Each date on the Reports page is its own date.** Picking a date for the Resource Pull Sheet changed the date on the House Management report instead. 
* **Production Attendees runs again for Griffin.** Their email group had been deleted in MyEmma, and the export fell over looking for it. A missing group now counts as an empty one and the export carries on.
* **Changing someone's role doesn't lose their theaters.** Switching a login from Theater user to Box office or Administrator wiped the theaters attached to it. They stay now (but are ignored until the user is changed by to a Theater user)
* **"Your page was out of date. Please try again."** If you send a form from a page that's been sitting open too long, or from before you logged out and back in, you get that message and the page reloads. Do the thing again and it goes through. It used to be an error page.

————————

## Behind the scenes

Every change is now checked automatically for view-template mistakes and for known security advisories in the libraries we use, the web server got an update, and another batch of Rails settings moved to their modern values (three of nine done). Geeky details on request.

Jeremy

Hi all,

I've added digital tickets. At a venue that offers them, a patron can choose to get a QR code by email instead of picking tickets up. At the door, an usher scans the code and the order is marked Fulfilled. **THIS IS ONLY CURRENTLY FOR *DEAD OUTLAW* TICKETS.  WE ARE STICKING WITH MANUAL TICKETS FOR THEATER WIT IN THE NEAR FUTURE**

The one rule to remember: **a digital order is never printed. To print one, issue a paper ticket first.**

————————

## Nothing changes until we turn it on

Digital tickets are on for a venue only when its location has a **Digital ticket** block (Options > Building > Locations, Add block, kind Digital ticket). Its text prints at the top of digital-ticket emails, right above the code, and you choose which rooms it applies to like any other location block. Until one exists, checkout and the box office work exactly as before.  I’ve already set this up for the Biograph.

There is also a **Non-digital ticket** block, the mirror image: it is sent only with box office pickup orders, in the same spot under the ticket summary. Use it for pickup instructions, such as where to queue. It doesn't turn digital tickets on or off.

The location's email preview gains **Preview digital confirmation** and **Preview digital reminder**, so you can see what those patrons get before anyone buys.

————————

## Box office

* **Online**, patrons at a digital venue see "How would you like your tickets?" with the digital ticket selected. Their email has the code.
* **When you enter an order**, the **Tickets** choice starts on **Email a digital ticket** for a performance more than two hours away and on **Pickup at box office** for a walk-up. If there's no email address, the order is placed as pickup and the confirmation says so.
* **Ticket classes can be set to Physical Only** under Admission type (on the ticket class, the default ticket class and resourced classes). Student tickets, for example, or membership tickets (I updated this in the database already). An order with any of those tickets is never digital because we need to verify identity, etc.
* **To change a placed order**, use **Issue Digital Ticket** or **Issue Paper Ticket** in the Tickets box on the order page. Issuing a digital ticket emails the patron the code right away. Issuing a paper ticket sends nothing, and the code they already have stops working.
* **Fulfill Selected skips digital orders** and tells you how many it skipped. Print Tickets leaves them out too.
* **Digital orders have a small phone icon** after the order number in the orders list.
* Exchanges keep the patron's choice when the new performance allows it, and splits give each new order its own code. If a patron needs the new code, Resend Confirmation.

————————

## House management

Ushers scan with **Stagemgr Scan**, an Android app I'll install on the phones we use at the door. Point it at the patron's code and the whole screen answers:

* **Green**, one beep: admitted. It shows the name and the seats, or the number of tickets for general admission.
* **Yellow**, three beeps: look before you wave them in. Either the order was already admitted (it says when, and by which phone)
* **Red**, a long tone: not a valid ticket, , or the ticket is for a different performance. One for the box office to sort out. Send the patron there.

A code admits from 90 minutes before curtain to 90 minutes after. If the lobby Wi-Fi drops, keep scanning: the phone answers from the list of the day's tickets it already holds and uploads the scans when the connection returns.

If a patron's phone is dead or they can't find the email, admit them from the order page: click **Issue Paper Ticket** in the Tickets box, then **Fulfill Order**, and the tickets print as for any pickup order. Their emailed code won't admit after that.

A scanned order's page has a **Door scans** box under the buyer, listing each scan with its time, result and phone. A printed order says "Fulfilled: Paper ticket" with the time, and everything fulfilled before this release reads as paper. The Production Attendees and Daily Receipts downloads have **fulfilled_via** and **fulfilled_at** columns, and the Ticket Revenue analysis counts tickets **Fulfilled with paper tickets** and **Fulfilled digitally**.

Once a patron is admitted, opening their code on their own phone shows the performance and their seats, so they can find their way without asking.

————————

## Scanning

There's a new **Scanner devices** page under Options > Building, for box office staff and administrators. Each usher phone is a device: add one, give it a name like "Lobby phone 1", and the page shows a QR code for the app to scan, once, within 15 minutes. **Pair again** issues a new code (the old phone stops at once), and **Revoke** shuts a lost phone out for good. Ushers don't need Stagemgr logins. Each device's page lists its recent scans, so we can see what happened at the door.

If the device has no internet connection, it has a cached list of tickets on it to validate codes without the internet. When the device finally connects to the internet, the orders will be fulfilled in our master database.  Note that the devices don’t talk to each other in offline mode so a ticket can be validated on multiple different devices when offline.

As always, the manual has the details: House Management > Digital Tickets.

Jeremy

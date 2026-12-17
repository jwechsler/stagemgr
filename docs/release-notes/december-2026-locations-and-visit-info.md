Hi all,

This one is about Dead Outlaw. It plays at the Biograph, and until this release every confirmation and reminder email we send assumed the patron was coming to Belmont. A Dead Outlaw ticket buyer would have been told to park in our lot and eat at Kubo. Not helpful!

So the system now knows that there are buildings other than ours, and each building says its own thing to the people headed there. 

————————

## Every building has its own visit information

**Before:** the "About your visit" part of the confirmation and reminder emails (directions, dining, seating policy, the bar) was written once, for Belmont, and baked into the software. The only hack was something I rigged up in 2024 for a single show at the Cervantes Institute: if a production was marked "External", the whole section vanished. Dead Outlaw isn't marked External, so the hatch didn't even open.

**Now:** there's a new **Locations** page under Options > Building, next to Venues. A location is a building. Each venue (a room) belongs to one, and each location has its own list of **visit information blocks**: a title and some text, in whatever order you like. Theater One, Two and Three all belong to Theater Wit, so they share one set of blocks and there's one place to edit them.

What a patron gets is decided by the room the show is in. Nothing else. The External production class no longer has anything to do with email.

* **A block can be for every room in the building, or only some.** "Finding Theater Three" can go to Theater Three patrons and nobody else.
* **You can reorder blocks** with the up and down arrows.
* **The address is not added for you.** If patrons should see it in the visit section, write it into a block. Ours is the first line of Getting Here. The address is used in the bottom right of the confirmation and reminder emails.
* **A building with no blocks gets no visit section at all.** I am going to update the Biograph based on Porchlight’s info.

————————

## See the email before a patron does

On each location's page there are two new buttons, **Preview confirmation** and **Preview reminder**. They open the real email, built for a pretend order in the room you pick, in a window you can scroll. Nothing is sent to anyone.

When you're editing a single block there's also **Send sample email**, which mails you a confirmation with your unsaved text in it. This is basically for convenience and because we are reusing the widget from the production and theater pages.

————————

## "Tickets will be waiting at the…"

Each location also says where tickets wait (**box office** unless you change it), its pickup window and when doors open. The emails, the order page and the calendar feed all use the building the performance is actually in. For a show away from Belmont, the sidebar of the email adds **Your performance is at:** with the building's name and address.

————————

## Also playing and Now playing

**Also playing** (the three shows in the sidebar of the email) used to be any three of our upcoming shows. It's now drawn from shows in the same building as the patron's performance, whoever is presenting them, plus our own productions and co-productions wherever they are. So a Belmont patron can be told about Dead Outlaw, and a Biograph patron hears about what's on at home. A show somewhere else says where it is.

**Now playing** on the website: rooms in other buildings only show our own productions and co-productions, and only when they're playing now or open in the next two weeks. Our three rooms behave as they always have.  A later version will expand this for the Physical Theater Festival.

————————

## Non-refundable AND non-exchangeable

The line at the bottom of our confirmation and reminder emails used to say tickets were non-refundable, and that limited exchanges for health reasons may be available (per Covid). It now says **NON-REFUNDABLE and NON-EXCHANGEABLE.**

The exception is anyone holding a ticket class marked exchangeable (flex passes, mostly). They're told non-refundable only, which is what the checkout page already told them.

————————

## Other Bug Fixes

* **Import page theater lists are sorted.** The three "Associate to Theater" dropdowns were in no order at all. They now list active theaters only, us and our co-producers first, then everyone else, alphabetically. Thanks to Josh for noticing this.
* **The sample email no longer claims a 1:30 AM curtain.** It says 7:30 PM, like a normal theater.

————————

## Behind the scenes

The words for our own building's blocks used to live in the code. They're in the database now, which is why you can edit them, and the old files are gone. The calendar feed is written in a way that means nobody can catch it half-finished, and it has a tidier home on the server. I also found the confirmation email quietly doing something with the production's confirmation message that it had no business doing, and whose result was never used. Gone. Geeky details on request.

As always, the manual has the details: Setup > Locations.

Jeremy

# Site themes

A **site theme** is a directory of view overrides carrying one house's editorial
copy. Stagemgr ships generic, unbranded copy in `app/views/`; a theme replaces
the handful of files where your house needs to speak in its own voice.

Themes live in this repository on purpose. House copy is editorial, it gets
reviewed, and it should promote with a git branch like every other change —
rather than being edited live in a database or dropped onto a server at deploy
time, where nobody can diff it.

The one exception is **visit information** — getting here, parking, seating,
anything else patrons are told about the building. That differs from room to
room and the box office keeps it current, so it lives in the database as the
visit information blocks of each location, edited by staff under Locations in
the admin screens. A theme can only seed it (see
[Visit information](#visit-information) below).

## Creating one

```sh
bundle exec rake setup:site[myhouse]
```

That copies `sites/example/` to `sites/myhouse/` and adds `site_theme: myhouse`
under `all:` in `config/server.yml`. (Without the rake task: copy the directory
yourself and uncomment the `site_theme:` line in `config/server.yml`.) Restart
the app; the boot log says `[SiteTheme] 'myhouse' active`.

A slug may contain lowercase letters, digits, hyphens and underscores. Anything
else stops the boot — which is what keeps `site_theme: ../../etc` from being a
path. (A `sites/<slug>` that is itself a symlink still points wherever it
points; that is a file a developer created on purpose in their own checkout, and
it is not treated as an attack.) A slug whose directory does not exist only
warns, and the app serves generic copy — so a checkout that has never had
`sites/` deployed to it still starts.

## Layout

```
sites/myhouse/
├── README.md            notes for whoever edits this next
├── views/               shadows app/views/, same relative paths
│   ├── shared/_house_thanks_line.html.haml
│   └── order_mailer/…
├── visit_blocks.yml     seeds the home location's visit information (optional)
├── locales/en.yml       loaded last, so these keys win
└── images/              source-of-truth artwork, NOT served (see below)
```

A new theme starts empty — `sites/example/` ships no views at all, because a
blank override is worse than no override (it would render an empty section
rather than the generic one). You add files to it by copying the generic ones,
as `sites/example/README.md` describes.

## The override rule

**Any file under `sites/<slug>/views/` shadows the same relative path under
`app/views/`.** `sites/myhouse/views/order_mailer/_seating_policy.html.haml`
replaces `app/views/order_mailer/_seating_policy.html.haml` everywhere it is
rendered. This works for public pages, mailer templates and layouts alike,
because the theme directory is prepended to the view paths of both
`ActionController::Base` and `ActionMailer::Base` at boot.
A theme that overrides the public page layout must supply what
`layouts/standalone` does; see
[Site wrapper layouts](../docs/manual/developer/configuration.md#site-wrapper-layouts).

To override a file: copy the generic one, edit the copy, leave the original
alone. **Never edit `app/views/` for house copy** — the next house to install
Stagemgr gets whatever is there. An override is a replacement, not a patch: your
file renders and the generic one does not, so anything you leave out is simply
gone from the page.

`sites/<slug>/locales/*.yml` are appended last to `I18n.load_path`, so their
keys beat `config/locales/`. Today that mechanism carries exactly one string
(the donation receipt's subject line); everything else with a voice is a view.
The load path is built at boot, so **adding a locale file to a theme needs a
restart** — I18n only watches files it already knows about. Editing one that is
already there is picked up on the next request in development.

### Keep overrides small

An override never receives fixes made to the generic file. A whole-page
override silently misses every later improvement to that page. So prefer
overriding a small leaf partial — `shared/_house_thanks_line` is the model —
over a full template, and if the string you want to change is buried in a large
file, extract it into a partial in `app/views/` first and override that. Several
such partials are extracted later in this branch for exactly this reason.

### Admission-aware ticket emails

A ticket class's `admission` (digital/physical, physical only, virtual, or other) decides
which parts of the confirmation, reminder and followup emails render. The
generic composing templates make that decision, so the "About your visit"
section — the location's visit information blocks, including the built-in
seating block that renders `_seating_policy` — is simply not rendered for an
order with no in-person tickets, and an override of `_seating_policy` needs no
admission logic of its own. That partial receives `order` and `location` (the
performance's location) as locals. The admission-specific wording is in three
small leaf partials under `order_mailer/`, which are the override points:

- `_in_person_ticket_summary` — "We have N tickets reserved… waiting at the box
  office" (confirmation) and "Just a reminder, you have N tickets" (reminder,
  `reminder: true`)
- `_virtual_ticket_summary` — the same for virtual tickets; stream links belong
  in the ticket class's email annotation, not here
- `_followup_opening` — the first sentence of the producing-house followups,
  with an `in_person: false` variant that doesn't mention a visit

## What goes where

Three tiers, in order of preference:

| Kind of string | Where it belongs | Example |
|---|---|---|
| A **fact** | the `theater:` block of `config/server.yml` (building facts: the home location) | phone, social URLs; street address, doors-open time and ticket-pickup window come from the home location, with the config keys as fallback |
| A **proper noun** | nothing — it is already `TheaterInfo#name` | "Thank you for supporting *Wilma Theater*" |
| **Editorial copy** | a theme view override | "…and the many storefront theaters that make our home so special" |

Reach for a theme override only for the third. Facts are read on nearly every
public page and in nearly every email, and a config key means one place to
change a phone number instead of a grep across a theme.

Visit information sits outside the three tiers: it is editorial, but it belongs
to a building rather than to the house, so it is data — the visit information
blocks of each location — and not a theme view.

⚠️ **The house name is database-driven.** It is the `name` of the Default
theater row, not a config key or a theme string. Renaming that row in the admin
renames your house in every public page and every email at once. That is
intended — but it means a careless rename is a very visible edit.

## Visit information

A theme may ship `sites/<slug>/visit_blocks.yml`: a YAML list of blocks, in
display order, each with a `title:`, an optional `kind:` (`text`, the default,
`seating_policy` for the built-in seating and admission block, or
`digital_ticket` for the text shown with the QR code in digital-ticket emails,
or `non_digital_ticket` for the text shown in box office pickup emails), for
text, digital ticket and non-digital ticket blocks a markdown `body:`, and an
optional `venues:` list of the home location's venue names the block is
limited to. A venue offers digital tickets when a `digital_ticket` block
applies to it, and at most one may. The header of
`sites/example/visit_blocks.yml` documents the format. Load it with

```sh
bundle exec rake setup:visit_blocks
```

which writes the blocks into the home location once. It never overwrites: if the
home location already has any blocks the task leaves them alone, and from then
on staff edit them under Locations. The file is a starting point for a new
install, not a source of truth.

## Images

Themes serve no assets. `sites/<slug>/images/` is a place to keep the artwork of
record (an artistic director's signature, a logo) so it is versioned with the
copy that uses it — nothing serves it.

Email clients cannot fetch anything from this application, so image URLs in mail
must be absolute and publicly reachable. Set them as facts
(`theater: logo_url:`, `theater: signature_image_url:`) pointing at your
own web site, or hard-code the absolute URL in a theme partial.

## Testing a theme

The test suite runs with no theme active, against the generic copy, so a broken
theme cannot mask a broken default. To exercise a theme in a spec:

```ruby
SiteTheme.with_theme('myhouse') do
  # views and locales are installed for the duration of the block
end
```

A mailer smoke spec added later in this branch uses that to render every
customer-facing email under the `theaterwit` theme and assert its copy is
intact. Add your own house to it — a partial renamed under `app/views/` but not
in your theme raises only when that theme is active, so nothing else in the
suite would catch it.

# STAGEMGR DEVELOPMENT GUIDE

## Project Overview
Stagemgr is a ticketing platform to sell tickets to end users for live events.  It supports multiple theatre venues, multiple producing companies and all necessary backend operations for box office service. 

## Stagemgr development

1. The development environment runs in Docker. `stagemgr/docker-compose.yml` is the primary stack (app + mysql + redis); Theater Wit's workspace layers the Foundation marketing site on top of it from `../site/`.
2. Stagemgr has its own git repository, and the parent workspace directory is not one. Run git commands from the stagemgr directory.
3. RSpec tests can be run directly from the stagemgr directory without proxying through Docker.

## Setup, Configuration and Theming

Developer documentation lives in `docs/manual/developer/` (published to
stagemgr.theaterwit.org) and `README.md`. The essentials:

- **`rake setup:*`** (`lib/tasks/setup.rake`, implementation in `lib/tasks/setup/`)
  scaffolds and checks an install: `setup:config` copies `config/*.yml.example` →
  `config/*.yml` and `.env.example` → `.env` (never overwrites, no Rails boot);
  `setup:bootstrap` creates the DB and loads `db/schema.rb`; `setup:site[slug]`
  creates a theme; `setup:wizard` runs the whole first-run sequence;
  **`setup:doctor`** is the health check — run it first when something is wrong.
  `config:setup` is a deprecated alias for `setup:config`.
- **Secrets go through `AppSecrets`** (`lib/app_secrets.rb`), never bare `ENV[]`
  or `Rails.application.credentials`. Order: non-blank ENV → encrypted
  credentials → (deprecated, `resque_admin_password` only) `config/server.yml`.
  Blank ENV counts as absent. `lib/required_secrets.rb` aborts a production web
  or resque boot when a required secret is missing from both sources.
- **House copy lives in `sites/<slug>/views/`**, selected by `site_theme:` in
  `config/server.yml`; those files shadow the same paths under `app/views/` for
  pages and mail alike. Theater Wit's copy is `sites/theaterwit/`. Never put a
  specific theater's name, phone or address in `app/`, `lib/` or `config/`. See
  `sites/README.md`.
- **Plain facts** (phone, address, pickup window, social URLs, artistic
  director) are the `theater:` block of `config/server.yml`, read through
  `TheaterInfo` / the `theater_info` view helper. The house's *name* is not a
  key — it is `Theater.default_theater.name`.
- **The test environment reads the tracked `config/server.yml.example`**, not
  your gitignored `config/server.yml` (see `config/environments/test.rb`), and
  cucumber forces `RAILS_ENV=test` too. A key the specs need goes in that file's
  `test:` block, whose sentinel values (`555-BOX-OFFICE`, `Test Director`, …)
  are asserted by specs and features.

- **Format dates and times explicitly**: `time.to_formatted_s(:hour_min)`, never
  `to_s(:hour_min)`, and never a bare `Time#to_s` (including `"#{time}"`,
  `= time` in HAML, a Time in a CSV row). On Rails 7.1+ `to_s(:hour_min)`
  raises, and a bare `to_s` prints `2026-09-28 19:30:00 -0500`, not the house
  `%m/%d/%Y` format. `spec/support/bare_time_to_s_detector.rb` fails RSpec
  and Cucumber on a bare call from app code (`BARE_TIME_TO_S=report` to list
  without failing). It cannot see a call made inside a gem, so format a Time
  before handing it to one: a datatable cell, a chart key. Deprecations raise
  in the test environment.

## Agent workflow
- The main session plans, splits work into small tasks, and reviews results.
- Hand implementation to the `coder` subagent and tests to the `tester` subagent
  (`.claude/agents/`) when a task is big enough to repay a subagent's start-up
  reading: a feature phase, a change across several files, new specs. Make an edit
  directly when briefing a subagent would cost more than the edit: a change of a
  line or two whose exact text is already known. Every handoff states the goal,
  the files in scope, and what "done" means.
- First-pass implementation and new tests go to `coder` / `tester` on the model
  their definitions pin (Opus).
  Small, fully specified fix-ups go to the same agents with `model: "sonnet"`:
  a review finding or orchestrator correction that names the file, the lines
  and the exact change (rename, swap a call, hash a key, delete a `require`,
  drop a spec example). Anything that needs design judgement, touches more
  than a couple of files, or has no spec to check against stays on Opus.
  Low-complexity non-coding tasks (lookups, sweeps, log or DB checks, running
  known specs) may also go to an agent on `model: "sonnet"`.
- Evaluate every subagent report critically: read the actual diff, check it against
  the plan and these conventions, and send it back with specific fixes if it falls
  short. Work is not done until the tester reports green.
- Keep tasks small. If a subagent stops at its turn limit, narrow the task rather
  than just retrying it.

## Review checklist
What a code review of this repository applies on top of the rules above. The
review method itself (for example a `peer-review` skill) lives in each
developer's own Claude configuration, not here.

- **Diff base**: PRs target the newest `release/YYYY-MM<letter>` branch, not
  master (master is production and moves only on a release merge or hotfix):
  `git for-each-ref --format='%(refname:short)' --sort=refname 'refs/remotes/origin/release' | tail -1`.
  A hotfix cut from master is reviewed against `origin/master`.
- **Lint the changed files**: `bundle exec rubocop <changed .rb files>` and
  `bin/haml-lint <changed .haml files>` (use the binstub; `bundle exec haml-lint`
  crashes). CI runs both, and a dependency audit (`bundler-audit`) beside them.
  haml-lint fails only on messages outside the baseline in `.haml-lint_todo.yml`;
  the baseline only shrinks. The default run hides a view's baselined messages,
  so in a view you touch list them with `bin/haml-lint -c .haml-lint_base.yml <file>`,
  fix them and regenerate the baseline rather than adding to it
  (`docs/manual/developer/linting.md`).
- **Tests**: `bundle exec rspec <spec files>` and `bundle exec cucumber <feature files>`,
  never two test processes at once. Delete `public/assets` before `@javascript`
  scenarios after any JavaScript or stylesheet change, or they run stale assets.
  Each `app/**` file's spec is the same path under `spec/`.
- **Coverage**: SimpleCov runs with every `rspec` invocation, but `coverage/`
  reflects only the last run, usually a targeted one, and sees no JavaScript or
  views. Treat it as measured only for specs run during the review.
- **House rules to check against the diff**: secrets through `AppSecrets`; no
  specific theater's name, phone or address in `app/`, `lib/` or `config/`;
  explicit date and time formatting; `Date.current` / `Time.current`, never
  `Date.today` / `Time.now`; any change to a `TicketClass` form or attribute
  mirrored onto `DefaultTicketClass`; specs that need a `config/server.yml` key
  read the `test:` block of `config/server.yml.example`.
- **Plan context**: `.remember/today-<date>.md` and `.remember/recent.md`
  (entries tagged with the branch name), `plan-*.md` in the repository root,
  and `docs/release-notes/`.

## Capacity gotcha
`Production#capacity` returns `seat_map.capacity` (live seat count) whenever a seat map is assigned, silently
overriding the stored column; read the manual value with `production.read_attribute(:capacity)`. Troubleshooting
helpers for inventory, orders, Resque, DB and capacity live in the `stagemgr-debugging` skill.

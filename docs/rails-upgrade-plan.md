# Rails Upgrade: Recommendation, Risk Assessment and Plan

*Prepared 2026-09-28 against `master` at Rails 6.1.7.10 / Ruby 3.2.2.
Status updated 2026-12-25: production runs Rails 7.2.3.2 on Ruby 3.3.12.*

**Status at 2026-12-25.** Releases 1 and 2 below are done and deployed, and two
of the nine defaults flips that follow Release 2 have shipped (a third is on
`release/2027-01a` as of 2026-12-26). What
remains to reach Rails 8.1 and Ruby 3.4: defaults flips 4 to 9 and the
`has_many_inversing` flip, the 8.0 and 8.1 version steps, their defaults, and
the Ruby 3.4 window. That work now ships through the regular release batches
(`release/YYYY-MM<letter>`, see
[Branches and Releases](manual/developer/releases.md)), in the same stream as
a set of application changes planned for early 2027. The order of
that stream is in §4, "Release batches, early 2027". Sections 1 to 3
keep the audit as it was written; statements that have since changed are marked
with a date.

## 1. Recommendation

**Upgrade to Rails 8.1 (and Ruby 3.4) in three production releases:
cleanup on 6.1, then 6.1 → 7.2, then 7.2 → 8.1.** Every intermediate minor
version (7.0, 7.1, 8.0) is still stepped through on the branch and in CI so its
deprecation warnings get used, but it isn't deployed. See §4.

Do not stop at Rails 7. Per the Rails maintenance policy (security fixes for two
years after a minor's first release):

| Version | Released | Security support ends | Status today |
|---|---|---|---|
| 6.1 (current) | Dec 2020 | Oct 2024 | **Unsupported for ~2 years** |
| 7.0 / 7.1 | Dec 2021 / Oct 2023 | Apr 2025 / Oct 2025 | Unsupported |
| 7.2 | Aug 2024 | Aug 2026 | **Already unsupported** |
| 8.0 | Nov 2024 | Nov 2026 | ~2 months left |
| 8.1 | Oct 2025 | Oct 2027 | Supported (8.1.4, Sept 2026) |

Rails 7.2 — the natural "Rails 7" stopping point — went out of security support
last month, so a "Rails 7" upgrade would land on an unpatched framework. Rails
8.1 is the only target that buys meaningful runway, and the incremental cost of
7.2 → 8.1 is small for this codebase (about two days; see §4).

(2026-12-25: 8.0 left security support in November 2026; 8.1 remains the
target.)

Ruby 3.2 also reached end-of-life in March 2026, and the newest releases of
several gems already require Ruby ≥ 3.3. Go to **3.3 early** (it runs today's
Rails 6.1 app fine — the audit booted it on 3.3.6) and **3.4 at the end**.

What we are *not* recommending: the Rails 8 "Solid" defaults (Solid Queue,
Solid Cache, Solid Cable), Kamal, or Thruster. They are new-app defaults, not
requirements. Resque + Redis, Passenger under Nginx and the Linux production
host all keep working on Rails 8.1; replacing them would add risk without being on the upgrade's
critical path.

### Why this is tractable

The codebase is in better shape than a typical 6.1 app:

- Zeitwerk is already the autoloader; `zeitwerk:check` passes.
- None of the classic landmines: no `update_attributes`, `before_filter`,
  `render :text`, `redirect_to :back`, positional `serialize`,
  `attr_accessible`, `require_dependency`, or `.js.erb` templates.
- Cookies already use the JSON serializer; ActiveStorage already uses vips.
- CI already runs RSpec (214 spec files) and Cucumber (25 features) against
  MySQL 8 and Redis on every push.
- Most blockers are gem pins with a released fix, or unused gems to delete.

Estimated effort: **~8–12 focused dev-days** of code and verification, which at
part-time pace (one developer + Claude) is roughly **6–8 calendar weeks**. That
means three release windows (plus optional separate windows for the asset-pipeline
change and each Ruby bump), with small follow-up deploys that flip framework defaults.

## 2. Current state (audit summary)

**Stack (2026-12-25):** Rails 7.2.3.2 (`Gemfile.lock:402`; 6.1.7.10 at the
audit), Ruby 3.3.12 in production since the 2026-11e release,
`config.load_defaults 6.1` (`config/application.rb:28`, with `has_many_inversing`
held at `:43` and the 7.x defaults being flipped file by file, see Release 2's
defaults flips), MySQL 8 (utf8mb4_0900),
Redis via Resque 2.6, Sprockets 4 + jsbundling-rails (esbuild, since 1c), Passenger
under Nginx on a Linux host (an x86_64 cloud VM, 4 vCPU / 8 GB; Ruby via rbenv,
system Node 22 and yarn 1), deployed by `bin/deploy` (git pull → bundle → yarn →
migrate → doctor → precompile → restart).

### Gem blockers

| Gem | Locked | Problem | Fix |
|---|---|---|---|
| authlogic | 6.6.0 (was 6.4.3, then 6.5.0) | 6.5.x allows AR `< 8.1`; 6.6.0 needs Rails >= 7.2 | 6.5.0 done in 1d; 6.6.0 done in 2c. 6.6.0 allows Active Record `< 8.2`, so it covers 8.1 |
| exception_notification | 5.0.1 (was 4.5.0) | actionmailer `< 8` | 4.6.0 in 1b, 5.0.1 in 2b (allows `< 9`) |
| cucumber-rails | 3.1.1 (was 2.5.1, pinned) | railties `< 8` | 3.1.1 done in 1b; it allows railties `< 9`, so 4.x is optional at 8.x |
| rspec-rails | 7.1.1 (was 5.1.2, pinned `< 6`) | supports ≤ 7.0 | 6.1 → 7.1 → 8.0 per hop; 8.0 remains, at 3a |
| connection_pool | 2.5.5 (pinned `~> 2.5`, `Gemfile:9`) | version 3 breaks Rails 7.x `RedisCacheStore` at boot | Review the pin at 3a, with the rate-limit specs in place (see the batch section in §4) |
| resque-web | removed in 1b (was 0.0.12, 2017) | pulls twitter-bootstrap-rails `< 8`, sassc-rails, less | **Remove — unused.** The `/admin/resque` dashboard is `Resque::Server` from the resque gem itself (`config/routes.rb:37`) |
| sqlite3 | removed in 1b (was 1.6.9, pinned) | Rails 8 needs ≥ 2.1 | **Remove — unused** (every env is mysql2); also ends the lockfile platform churn |
| webpacker | removed (was 5.4.4) | retired upstream; webpack 4 needed `--openssl-legacy-provider` on Node 22 | Replaced with jsbundling-rails (esbuild) in 1c |

**Unused, delete:** activerecord-session_store (sessions are `:cookie_store`),
i18n-js, uglifier, jquery-timepicker-rails
(vendored/npm copy is what's loaded — verify), coffee-rails (removed in 1c; its
5 `.coffee` files held only generator comments), and the dev-group fossils wirble, bond, what_methods,
map_by_method, single_test, rbx-require-relative. Also `config/spring.rb`,
`config/initializers/footnotes.rb`, `config/resque_web.rb`, and the
`config.whiny_nils` lines.

**Bump opportunistically:** draper 4.0.6, simple_form 5.4, responders 3.2,
activeresource 6.2 (tktprint models), activestorage-validator 0.7/0.8,
resque 2.7 + resque-scheduler 4.11 + resque-retry 1.9, mysql2 0.5.7, chartkick
5.2, jquery-ui-rails 8, loosen the `nio4r`/`ffi` pins. Also image_processing
1.13.0 → 2 (`Gemfile.lock:277`), as its own small PR with or just after 8.1.

**Keep but watch (unmaintained, no Rails upper bound):**
rails-jquery-autocomplete, cocoon, ajax-datatables-rails, decent_exposure (3 controllers),
validates_formatting_of (2 uses), ri_cal (1 use), resque-lock-timeout
(0.4.1 is the only version compatible with resque 2/3), my_emma (git; deps are
unconstrained activemodel + httparty — fine).

**Deliberately out of scope:** money 7 / money-rails 2+ (breaking changes of its
own), redis 5 (forces replacing fakeredis with mock_redis), resque 3, stripe
beyond 11.x (capped by stripe-ruby-mock). Each is its own later project.

### Code blockers, by the version where they bite

| Where | Item | Severity | Location |
|---|---|---|---|
| 7.0 | Initializers autoload reloadable constants (the one deprecation warning today: `EmailValidator`) — becomes a `NameError` | Blocker | `config/initializers/monkey_patches.rb:2` requires every `lib/*.rb`; `lib/not_email_validator.rb`; `config/initializers/site_theme.rb` |
| 7.0 defaults | `redirect_to referer` raises `UnsafeRedirectError` for foreign referers once `raise_on_open_redirects` is on — inside the global exception handler | Must-fix | `app/controllers/application_controller.rb:126` |
| 7.0 defaults | `key_generator_hash_digest_class = SHA256` logs everyone out unless a SHA1 cookie rotator is added | Must-fix | `config/initializers/session_store.rb` |
| 7.0 → 7.1 | 43 `to_s(:format)` calls: deprecated in 7.0, **silently ignored** in 7.1 (dates print in the wrong format — tickets, reports, emails) | Must-fix | e.g. `app/helpers/admin/reports_helper.rb:17`, `app/models/week_select.rb:5`, `app/decorators/performance_decorator.rb` |
| 7.1 | `Time#to_s` stops honoring `Time::DATE_FORMATS[:default]`; implicit time interpolation changes format | Must-fix | `config/environment.rb`; e.g. `app/views/current_user/accounts/show.html.haml:23,29` |
| 7.1 | `legacy_connection_handling` config removed — boot failure | Blocker | `config/initializers/new_framework_defaults_6_1.rb:45` (file deleted in 1d; applied by `load_defaults 6.1`) |
| 7.1 | `config.fixture_path` → `fixture_paths` (dir doesn't exist; delete the line) | Must-fix | `spec/rails_helper.rb:37` |
| 7.1 | `Hash#deep_merge` override drops block support that ActiveSupport 7.1 relies on | Medium | `config/initializers/hash_extensions.rb` |
| 7.2 | `Rails.application.secrets` removed; the shim silently returns false | Must-fix | `lib/required_secrets.rb:143`, `config/secrets.yml`, `spec/lib/required_secrets_spec.rb:71` |
| 7.2 → 8.0 | Keyword `enum admission:` deprecated then removed | Blocker in 8.0 | `app/models/concerns/ticket_admission.rb:18` |
| any | 4 bare `.deliver` calls → `deliver_now` | Cleanup | `flex_pass_order.rb:52`, `send_membership_reminders.rb:9`, `send_flex_pass_reminders.rb:9`, `notification_task.rb:12` |
| eager load | `app/models/admin/report_request.rb` defines the wrong constant (dead code); `lib/extensions/my_emma_patches.rb` ignore rule points at the wrong path | Cleanup | `config/application.rb:31` |
| 7.2 | 18 `ActiveRecord::Base.connection` uses soft-deprecated (still work) | Deprecation | e.g. `app/services/audience_analysis.rb`, `app/models/reports/*_usage_report.rb` |

### Frontend

Sprockets does nearly everything (jQuery, jQuery UI, DataTables + yadcf,
Foundation 6.9 from `node_modules`, cocoon, chartkick, tagify, 39 views with
inline scripts relying on Sprockets-defined globals). The one exception is the
seat-map editor (Konva + 10 local ES modules), which **jsbundling-rails +
esbuild** bundles into `app/assets/builds/` for Sprockets to serve (1c, below).

**Target:** keep Sprockets (fully supported on Rails 8) with esbuild for the
seat-map editor only. Propshaft/importmap are *not* recommended now: the
jQuery-plugin load order, SCSS, and inline globals make that a large, separate
frontend project.

### Site theming

`sites/<slug>/views` shadowing uses only public API (`prepend_view_path` via
`on_load` hooks), so risk is low. Rails 7.1's `ActionView::PathRegistry` caches
resolvers per path, which makes the comment in `lib/site_theme.rb` inaccurate
but doesn't break behavior. Verify dev reloading under `sites/` and the
symlinked `ext_site_wrapper` layout after the 7.1 hop.

## 3. Risk assessment

Likelihood/impact are for this codebase specifically.

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| R0 | **Not upgrading.** Rails 6.1 has had no security patches since Oct 2024, on a system that takes card payments and stores patron PII. Ruby 3.2 is also out of support. Each month widens the gap and more gems drop 6.1. | Certain (ongoing) | High | This plan. |
| R1 | **Silent date/time format regressions** (`to_s(:fmt)`, `Time` default format) in tickets, confirmations, reports and exports. No exception, just wrong output. | High if unmitigated | High (customer-facing) | Sweep all 43 calls to `to_formatted_s` *before* 7.1; set `config.active_support.deprecation = :raise` in test; add spec assertions on rendered dates in mailer/ticket views; grep implicit time interpolation in views. |
| R2 | **Mass logout / session loss** when flipping the 7.0 cookie digest default. | High if unmitigated | Medium (staff mid-order, patrons mid-checkout lose carts) | Add SHA1→SHA256 cookie rotator in the same deploy; flip in a quiet window; remove the rotator a few batches later (§4). |
| R3 | **Authentication breakage** from the authlogic bump (administrator, box office and theater-user logins; there are no patron accounts). | Medium | High | Bump authlogic in an isolated PR; run the session/login specs and cucumber login features; manual check of login for each user role and of password reset. The same isolation applies to the sign-in changes in the 2027 batches (§4). |
| R4 | **Payment path regressions** (Stripe PaymentIntents via ActiveMerchant, stripe_event webhooks, refunds/exchanges). No Rails dependency in the gateway gems, but controllers/callbacks around them change. | Low | Very high | Keep stripe/activemerchant versions fixed during the upgrade; per-hop manual checklist in Stripe test mode: card purchase, 3DS, refund, exchange with differential, webhook receipt. |
| R5 | **Asset build fails on the production box.** The first esbuild build (webpacker→esbuild swap) and the native gem rebuild under a new Ruby both happen on the box for the first time at deploy. CI never runs those on the production host. (sass-embedded is not a host risk: `Gemfile.lock` already carries its `x86_64-linux-gnu` platform gem.) | Low–Medium | High (deploy aborts; site stays on old code if deploy is ordered right) | `assets:precompile` runs in CI (1a); do a dry-run precompile on the production box (in a separate checkout, under the new Ruby when it changes) before each deploy that touches assets or Ruby. The Gemfile's sass-embedded `< 1.98` cap was for the old macOS host; lifting it is a separate change, checked by the same dry run. |
| R6 | **Production host is newly adopted.** Production moved to a Linux cloud VM (x86_64, 4 vCPU / 8 GB) that has not yet been stress tested, and may be replaced by a dedicated machine in 2027. Its sizing is unproven under on-sale load, and host-specific setup (rbenv Ruby, the Nginx `passenger_ruby` line, system Node and yarn) lives only on that box. | Medium | Medium–High | Stress test the VM before Release 2 (Q6). Keep the host-specific steps written down and repeatable on a new machine: the Ruby 3.3 checklist in 1c is the template, and each later Ruby bump updates it. |
| R7 | **Autoload/eager-load surprises in production.** `app/models/**/` subdirectories are added as autoload roots, which are not eager loaded; one file defines the wrong constant. A class that loads fine lazily in dev can fail under eager load. | Medium | Medium | Fix the two bad files in Release 1; add a CI step that eager loads with `config.eager_load = true` (`bin/rails zeitwerk:check` plus a full eager load); consider `config.autoload_lib` in 7.1. |
| R8 | **Unmaintained gems break quietly** (rails-jquery-autocomplete, cocoon, ajax-datatables-rails, decent_exposure, resque-lock-timeout, ri_cal). | Medium | Low–Medium (admin UX) | Per-hop smoke list covers autocomplete (addresses, ticket orders), DataTables admin grids, cocoon nested forms, calendar export. Replace any that break rather than patching. |
| R9 | **Monkey patches interacting with new framework code** (`Hash#deep_merge`, `validates_credit_card` reopening `ActiveRecord::Validations`, HWIA `to_yaml` used by audited). | Medium | Medium | Delete `hash_extensions.rb` (equivalent to ActiveSupport); keep the others under spec coverage; re-run audited specs every hop. |
| R10 | **Test coverage gaps.** At the audit, Cucumber `@javascript` scenarios didn't run in CI, the legacy `test/` dir (65 files) was never run, and there was no precompile or eager-load check. Green CI can overstate safety for JS-heavy admin pages (seat maps, order entry, reseating). | High at the audit; Low–Medium now | Medium | Release 1a added precompile + eager-load checks to CI and a written manual smoke checklist; 1b deleted `test/`; CI now runs the `@javascript` features as their own step (`.github/workflows/test.yml:131-135`). The manual smoke checklist still covers what no suite drives. |
| R11 | **Mixed-version Resque jobs at cutover.** Jobs enqueued by old code run on new workers. | Low (arguments are plain IDs/strings) | Low–Medium | Pause the scheduler, let queues drain, deploy, restart workers (`bin/deploy` already restarts them). |
| R12 | **Rollback difficulty**, which is larger per release because Releases 2 and 3 each span several Rails versions. | Low | Medium | Rails upgrades here need no data migrations; `db/schema.rb` changes its dump notation, not its columns. Each release deploys with `load_defaults` held back, so until defaults are flipped, rollback is redeploying the previous release (`git revert` + `bin/deploy`). Flip the cookie digest last within 7.0's defaults, because rolling back past it logs users out. Schema migrations that ship with a release must be forward-compatible with the previous release's code, so a rollback leaves them applied (Release 2 ships three; see its deploy note). |
| R13 | **Passenger / Rack compatibility.** Rails 7.1+ allows Rack 3; old Passenger versions don't support Rack 3. | Low–Medium | High (site down) | Pin `rack ~> 2.2` through the upgrade (Rails 8.x still permits it; Sinatra 3 in `Resque::Server` also wants Rack 2); move to Rack 3 only after confirming the Passenger version. |
| R14 | **Framework defaults flipped wholesale** cause subtle behavior changes (e.g. `has_many_inversing`, `button_to` generating `<button>`, belongs_to strictness already on). | Medium | Medium | Releases deploy with defaults held back; `new_framework_defaults_X_Y.rb` settings are then flipped in small groups, each its own CI run and small deploy, before bumping `load_defaults`. |
| R15 | **Long-lived upgrade branches diverge** from `master` while ticketing work continues, and a multi-version release is harder to bisect in production. | Medium (Low under the batch scheme) | Medium | Everything version-independent shipped in Release 1 on 6.1, so the upgrade branches stayed short. Keep one commit per minor version (bisectable). Since 2026-12 the upgrade work also goes through the release batches, each retired when it merges, so nothing drifts for longer than one batch; the 8.x working branch is rebuilt on the open batch and lands as one batch of its own (§4). |

**Overall:** moderate, well-contained risk. The two highest-impact risks, R1
(date formats) and R4 (payments), are both preventable with targeted checks,
and R1 is neutralized in Release 1 before any Rails version changes.
The risk of *not* upgrading (R0) is the largest on the table.

## 4. Plan

### Release structure

The work ships in **three production releases**. Every Rails minor version is
still passed through, but in CI and development, not in production. (Status
2026-12-25: Releases 1 and 2 are deployed. Release 3 ships as release batches,
see "Release batches, early 2027" below.)

| Release | Production moves | Stepped through on the branch | Windows |
|---|---|---|---|
| **1** | Rails 6.1 (cleanup), Ruby 3.3, esbuild | — | 1–2 (1c may ship separately) |
| **2** | 6.1 → **7.2** | 7.0, 7.1 | 1, plus small defaults-flip deploys |
| **3** | 7.2 → **8.1**, then Ruby 3.4 | 8.0 | 1, plus small defaults-flip deploys |

Why each minor is still stepped through: Rails deprecates in one minor version
and removes in the next, so each intermediate version supplies warnings that
point at the exact lines to fix. Skipping a version turns those warnings into
crashes, or silent changes. The 7.1 `to_s(:format)` behavior is the worst example
here. Why the intermediate versions aren't deployed: 7.0, 7.1 and 8.0 are out
of (or nearly out of) security support, so running them in production adds
maintenance windows and soak time without adding safety.

**The key technique: upgrade the framework and flip its defaults separately.**
Each release deploys the new Rails with `config.load_defaults` held at the
*previous* release's value, and `new_framework_defaults_X_Y.rb` files left fully
commented out. The code runs on the new framework, while behavior-changing
defaults stay as they were. The defaults then get flipped in small follow-up
deploys, a few settings at a time. That keeps each release's behavior change
small, and it keeps rollback clean: until a default like the cookie digest is
flipped, redeploying the previous release is a pure code rollback.

Not everything is behind `load_defaults`. Removals (such as `legacy_connection_handling`,
`Rails.application.secrets`, and keyword `enum`) and some behavior changes
(`to_s(:format)`, `Time#to_s`) happen as soon as the version changes. That is what
the per-version commits on the branch are for.

**Branch discipline.** Release 2 lived on a branch (`rails-7.2`) with one
commit (or small PR) per minor version, each green in CI with deprecations
raising before the next one started, and `master` merged in at least weekly.
Everything that could land on 6.1 landed in Release 1, which kept that branch
short.

Since 2026-12 all work, the upgrade included, follows the batch scheme in
[Branches and Releases](manual/developer/releases.md): PRs target the newest
`release/YYYY-MM<letter>` branch, the batch merges to `master` in one step, is
tagged `vYYYY.MM<letter>` and deployed, and the next batch branch is cut from
it first. Anything that reaches `master` directly (a hotfix) is merged into the
open batch at once. For the rest of the upgrade that means:

- A defaults flip is an ordinary PR into the open batch, or a batch of its own
  when it must be isolated (see the batch table below).
- The 8.x version steps are still built on a working branch (`rails-8.1`), one
  commit per minor version, each green in CI with deprecations raising. The
  branch is cut from the open batch, refreshed from it weekly, and merged as
  the whole content of one batch.
- The batch replaces `master` as the thing the working branch tracks. There is
  no long-lived integration branch.

**Every production deploy** (releases and defaults flips alike) happens in a
short planned window: a weekday daytime with no on-sale, opening or show that
night. Beforehand, pause resque-scheduler, drain the queues, and take a MySQL
dump and a `storage/` snapshot. Then run `bin/deploy` and the manual smoke
checklist (§5). Soak each release for about a week before starting to flip its
defaults.

---

### Release 1: Stabilize on Rails 6.1 · ~3.5 days

Most of the upgrade's real risk is independent of the Rails version, so it
ships first, on the framework that's already running in production.

**1a. Safety net (~1 day)**

*Done on `rails-upgrade/release-1a`.*

1. CI runs `bundle exec rails assets:precompile` with `RAILS_ENV=production`,
   as `bin/deploy` does, so production's asset config is what gets built. It needs
   only a dummy `SECRET_KEY_BASE` (`RequiredSecrets` exempts rake) and the Redis
   service (the Resque initializer connects at boot); no database. It runs as the
   last step so compiled `public/assets` and `public/packs` can't shadow sources
   in RSpec or Cucumber.
2. CI runs `bin/rails zeitwerk:check`, then
   `Rails.autoloaders.each { |l| l.eager_load(force: true) }`. `zeitwerk:check`
   (and `eager_load!`) skip the `app/models/**/` autoload roots; `force: true` is
   what loads them. That load failed on both bad files, so the two fixes moved up
   from 1b.3: `app/models/admin/report_request.rb` is deleted (nothing
   referenced it), and the ignore rule now points at
   `lib/extensions/my_emma_patches.rb`.
3. **Moved to 1b.** `deprecation = :raise` in test waits until the
   EmailValidator initializer fix (1b.2) removes the one existing warning.
4. Manual smoke checklist: `docs/runbooks/upgrade-smoke-checklist.md`.
5. The lint workflow reads `.ruby-version` (no `ruby-version:` input).
6. Production logs deprecations (`config.active_support.deprecation = :log`,
   was `:notify` with no subscriber), so each release's warnings reach
   `log/production.log`.

**1b. Cleanup (~1.5 days)**

*Done on `rails-upgrade/release-1b` (items 1–7 below). Items 8 and 9 moved to
their own windows.*

1. Removed the unused gems: resque-web, sqlite3 (the lockfile platform churn
   is gone), activerecord-session_store, i18n-js, uglifier,
   jquery-timepicker-rails (the timepicker CSS is a vendored copy in
   `app/assets/stylesheets`; the JS call is commented out) and the dev
   fossils. resque-web also took twitter-bootstrap-rails, less,
   font-awesome-sass and sass-rails/sassc out of the bundle; the production
   `application-*.css`/`.js` digests are unchanged (Font Awesome 4.7 still
   comes from font-awesome-rails). `sprockets-rails` is now explicit.
   Deleted `config/resque_web.rb`, `config/spring.rb`, the footnotes
   initializer and the `whiny_nils` lines. **Kept decent_exposure**: three
   controllers use `expose` (the audit's "0 calls" was wrong).
2. Initializer autoloading: `monkey_patches.rb` now requires only the two
   autoloader-ignored files that reopen gem/framework constants
   (`validates_credit_card`, `my_emma_patches`); the rest of `lib/`
   autoloads. `lib/site_theme.rb` is ignored by the main autoloader and
   required once by its initializer. The `EmailValidator` deprecation is gone.
   Deleted the superseded top-level `app/lib/email_validator.rb` and
   `lib/not_email_validator.rb`: `Address` resolves `email:` to
   validates_formatting_of's `EmailValidator` and `Order` resolves `not_email:`
   to `EmailValidatable::NotEmailValidator` (pinned by
   `spec/models/email_validation_spec.rb`).
3. Deleted `hash_extensions.rb` (same recursion as ActiveSupport's
   `deep_merge`, minus block support; its only callers, the environment
   files, run before initializers anyway) and the legacy `test/` directory.
   One file there was live: factory_bot_rails loads `test/factories.rb` by
   default, so it moved verbatim to `spec/factories/general.rb`. The dev
   `/rails/mailers` previews went with it.
4. `.deliver` → `.deliver_now` (4 sites).
5. Dates and times (R1):
   - All 43 `to_s(:fmt)` calls (every receiver a Date/Time) are
     `to_formatted_s(:fmt)`.
   - Every bare `Time#to_s` that relied on `Time::DATE_FORMATS[:default]` now
     calls `to_formatted_s(:default)`: report "generated … on" lines, login
     times on the account page and user datatable, the report/import file
     lists, and the daily box office receipts report, whose day *grouping*
     keys on that string.
   - **Detector** (`spec/support/bare_time_to_s_detector.rb`, loaded by RSpec
     and `features/support/bare_time_to_s.rb`): fails either suite if app
     code reaches `Time`/`DateTime`/`TimeWithZone#to_s` with no format,
     including interpolation, CSV, `join` and ERB/HAML output.
     `BARE_TIME_TO_S=report` lists sites without failing. **Delete it once on
     Rails 7.1+**, where `to_s` no longer reads `:default`. RSpec found none
     (controller specs don't render views); Cucumber found three; the rest
     came from a grep.
   - Literal-format specs pin the ticket confirmation's date/time,
     `PerformanceDecorator#performance_time`/`order_link` and the report
     cell/CSV output.
6. The global exception handler follows a referer only when it is on this
   host and is not the failing path (`redirect_back`), otherwise `root_path`,
   so a foreign referer can't raise `UnsafeRedirectError` once
   `raise_on_open_redirects` is on.
7. Bumped rspec-rails 5.1.2 → 6.1.5, cucumber-rails 2.5.1 → 3.1.1 (cucumber
   7.1 → 9.2; `AfterConfiguration` became `BeforeAll`) and
   exception_notification 4.5.0 → 4.6.0. **authlogic 6.5 is deferred** to
   window 1d.
8. `config.active_support.deprecation = :raise` in test (moved here from 1a).
   Fixed the two remaining app deprecations: `CreditCardPayment#refund!`
   left a transaction block with `return` (6.1 commits, 7.0 would roll back
   the reconciled refund; it now uses `next`). The Simple Form
   `wrapper_options` warning came from the simple-form-datepicker gem's
   `DatepickerInput`, not from `app/inputs/datepicker_input.rb`, which Zeitwerk
   never loaded because the gem had already defined the constant. The gem's
   class now lives in that file with the new signature, and the gem is gone.

**Moved to their own windows:**

- **Framework defaults** (was 1b.8): see 1d below.
- **Ruby 3.3** (was 1b.9): the code and CI moved to Ruby 3.3.12 on
  `rails-upgrade/release-1c` (`.ruby-version`; CI follows it) and deploy with
  1c. `bin/deploy` aborts when the running Ruby differs from `.ruby-version`.
  The steps on the production box are the checklist under 1c's **Deploy**
  below.

**1d. Framework defaults (done 2026-11-07, branch `rails-upgrade/release-1-defaults`)**

*Done on `rails-upgrade/release-1-defaults`. The `has_many_inversing` flip itself
moved to Release 2; `cookies_same_site_protection` (`:lax`) and
`urlsafe_csrf_tokens` (`true`) shipped in the SameSite/CSRF follow-up PR. Rails 6.1 accepts
both CSRF token encodings, so sessions in flight across the deploy keep working.*

1. **Finding.** authlogic 6.4.3 required `ActiveRecord::Base` during
   `Bundler.require` (`authlogic/acts_as_authentic/base.rb:107`), before
   `config/initializers/new_framework_defaults_6_1.rb` ran. The Active Record
   and Active Job lines of that file therefore never applied: production ran
   with `has_many_inversing` off, legacy connection handling on and
   `retry_jitter` 0. (The Action View, Active Storage and `utc_to_local` lines
   did apply.)
2. Pinned authlogic `~> 6.5.0`, which loads once Active Record has loaded
   (allows AR >= 5.2, < 8.1). 6.6.0 needs Rails >= 7.2, so it moves to
   Release 2 (2c).
3. `config.load_defaults 6.1`; `new_framework_defaults_6_1.rb` is deleted. One
   explicit hold in `config/application.rb`, commented:
   `active_record.has_many_inversing = false` (flip moved to Release 2's
   defaults deploys, below). `action_dispatch.cookies_same_site_protection` and
   `action_controller.urlsafe_csrf_tokens` were held at first and shipped in the
   SameSite/CSRF follow-up PR; 6.1 accepts both CSRF encodings, so sessions in flight
   across that deploy keep working. `legacy_connection_handling = false` and the
   Active Job settings now apply; no multi-database code exists, so the first is
   a no-op in practice.
4. `HAS_MANY_INVERSING=1` forces inversing on in `config/environments/test.rb`
   (no other environment reads it), so the suite can be rerun with Release 2's
   behaviour at any time. `spec/config/framework_defaults_spec.rb` guards the
   settings above.
5. **One-side association rule:** never both `order:` (or `.order =`) and
   `<<`/`concat` for the same record. With inversing on, Rails 6.1 can append the
   record to the target twice (see Release 2). Six app sites were fixed:
   - the exchange hold-back payment is detached from the target after it is
     built, so `save!` no longer autosaves it (a card price-increase exchange
     would otherwise fail);
   - exchange offsets, credits and refunds are built unattached and attached by
     `concat`, which also stops $0 offsets leaking into the original order's
     payments;
   - the refund paths (`Payment#create_refund_payment`, `ReversalPayment`) no
     longer set `.order =` before `<<`;
   - `Order#create_proper_payment_in_amount_of!` and
     `ExternalPaymentType#create_refund_payment` were unreachable and are deleted.
6. Factories and specs now use `o.payments << FactoryBot.build(...)` (or
   `create(order:)` alone); `spec/lint/one_side_association_spec.rb` greps for
   the pattern and fails on a hit.
7. Dead code deleted on the way: `reload_associated` x3 (raised `ArgumentError`
   since Rails 5.1), the `all_line_items(reload)` flag, `FlexPass.fix_mangled_passes`
   and `has_many :exchange_payments`.
8. Manual checks: staff login/logout, theater-user login and password change (authlogic),
   card exchange up and down, refunds, membership purchase with a new address
   (all in the smoke checklist).

**1c. Replace Webpacker (~1 day)**

*Done on `rails-upgrade/release-1c`.*

1. jsbundling-rails with esbuild replaced the webpacker gem. `yarn build`
   bundles `app/javascript/seat_map_editor.js` (iife, minified, no source map) into
   `app/assets/builds/`, which Sprockets serves through `//= link_tree ../builds`;
   `assets:precompile` runs `yarn install` + `yarn build` first.
2. The empty `application` pack and its `javascript_pack_tag` in the main layout
   are gone, and `admin/seat_maps/editor.html.haml` loads the editor with
   `javascript_include_tag`.
3. Deleted webpacker, `config/webpack/`, `webpacker.yml`, `babel.config.js`,
   `postcss.config.js`, `.browserslistrc`, `bin/webpack*` and the unused npm
   packages: `@nathanvda/cocoon`, `chart.js`, `chartkick`, `jquery`,
   `jquery-timepicker` and `jquery-ujs` (Sprockets takes those libraries from
   their gems) plus `@rails/webpacker`, `webpack`, `webpack-cli` and
   `webpack-dev-server`.
4. The 5 `.coffee` files held only generator comments, so they were deleted and
   coffee-rails was dropped.
5. `bin/deploy`, `bin/docker-entrypoint` (runs `yarn build` on start), `bin/setup`,
   CI (a separate `yarn build` step) and the developer docs describe the esbuild
   build. RSpec and Cucumber build the bundle on demand, when it is missing or
   older than its sources, through `spec/support/javascript_build.rb`.
6. Dry-run `assets:precompile` on the production box before deploying.

**Deploy.** One window, or two if you'd rather ship 1c on its own, since it's
the only step that changes the production asset build. The code and CI moved to
Ruby 3.3.12 on `rails-upgrade/release-1c`, so this release also moves production
from Ruby 3.2.11 to 3.3.12.

On the box (user `deploy`, checkout `/home/deploy/stagemgr`, rbenv in
`/home/deploy/.rbenv`), in order:

1. `rbenv install 3.3.12` (done 2026-11-19).
2. In `/etc/nginx/sites-available/stagemgr`, change the hard-coded
   `passenger_ruby /home/deploy/.rbenv/versions/3.2.11/bin/ruby` (line 67) to
   `/home/deploy/.rbenv/versions/3.3.12/bin/ruby`, or delete it so the shim in
   `/etc/nginx/conf.d/mod-http-passenger.conf` applies. Then `sudo nginx -t`.
   Do not reload yet. Until Nginx reloads, Passenger keeps running 3.2.11.
3. Run `bin/deploy`. Its Ruby check passes once the pull brings the new
   `.ruby-version` (the rbenv shim reads it in the checkout); gems install under
   3.3.12; `assets:precompile` runs `yarn install` + `yarn build`. Its Passenger
   restart and smoke check still run under 3.2.11, which has none of the new
   gems, so expect the smoke check to fail and go straight to step 4.
4. `sudo systemctl reload nginx` (or the host's equivalent) so Passenger picks
   up the new `passenger_ruby`. Restart the Resque workers and scheduler under
   3.3.12: `bin/deploy` already restarted them through `script/resque-worker`
   and `script/scheduler` (`nohup bundle exec` from the checkout, so the shim
   gives them 3.3.12), but anything that starts them some other way (Q5) needs
   pointing at 3.3.12 too.
5. Confirm with `passenger-status` and `passenger-config about ruby-command`
   (both should report 3.3.12), check the workers' Ruby, rerun the smoke `curl`
   from `bin/deploy`, and work through the smoke checklist (§5).

**Rollback:** check out the previous release, put the `passenger_ruby` line back
to `/home/deploy/.rbenv/versions/3.2.11/bin/ruby`, and reload Nginx. Ruby 3.2.11
and its gems stay installed, so nothing needs reinstalling.

Keep this list current: it is also the record of what a replacement host needs
(R6).

---

### Release 2: Rails 6.1 → 7.2 · ~3.5 days + defaults flips

*Done on `rails-7.2` and deployed: released to `master` as `v2026.11f` (tagged
2026-12-06). The defaults flips are in progress, 2 of 9 shipped and a third
on `release/2027-01a`; see "Defaults flips" below.*

On branch `rails-7.2`, one commit per step. `load_defaults` stays at `6.1`
throughout. `app:update` generates `new_framework_defaults_7_0.rb`, `_7_1.rb` and `_7_2.rb`;
leave them fully commented out.

**2a. → 7.0**

1. Bump `rails ~> 7.0.0`. Run `bin/rails app:update` and review each diff by hand;
   don't accept overwrites of `config/environments/*` blindly.
2. Pin `rack ~> 2.2` (see R13).
3. Convert the enum to `enum :admission, ADMISSIONS, prefix: true`.
4. Fix every new deprecation until CI is green.

Done 2026-11-30 on `rails-7.2` (Rails 7.0.10; RSpec, RSpec with `CI=1` and the
full Cucumber suite green locally). What it took beyond the four steps:

- `app:update` overwrites were all declined except `config.server_timing` in
  development and `config.eager_load = ENV['CI'].present?` in test.
- The 7.0 Active Storage update migration (nullable blob `checksum`) ships with
  Release 2. `db/schema.rb` was re-dumped once by 7.0 (header and datetime
  precision notation only).
- `ActiveRecord::Associations::Preloader.new.preload` is gone in 7.0
  (`Preloader.new(records:, associations:).call`); it crashed the
  sales-by-performance report.
- Two datatable cells held a raw `Time` (`created` on the address/membership and
  flex pass orders tables). The datatables gem stringifies cells itself, so the
  bare-`Time#to_s` detector, which ignores calls made inside other gems, never
  saw them. All 22 datatables were swept; treat any other gem that stringifies
  app values the same way before 2b.

**2b. → 7.1**

1. Bump `rails ~> 7.1.0`, run `app:update`, and bump rspec-rails to 7.1 and
   exception_notification to 5.
2. Remove the removed `legacy_connection_handling` setting if anything still
   sets it, and remove the `fixture_path` line in `spec/rails_helper.rb`.
3. Confirm the date-format sweep with rendered output (mailers, tickets,
   reports), and audit implicit `Time#to_s`.
4. Adopt `config.autoload_lib(ignore: %w[tasks templates])`, reconciling it with the
   existing `autoload_paths` and ignore list.
5. Verify site-theme reloading and the `ext_site_wrapper` symlink.

**Done 2026-11-30** (Rails 7.1.6, rspec-rails 7.1.1, exception_notification 5.0.1; rack still
2.2; `load_defaults 6.1`; `new_framework_defaults_7_1.rb` fully commented out). RSpec (plain and
`CI=1`) and the full Cucumber suite are green. No new Active Storage migrations.

- `connection_pool` is pinned to 2.x. Version 3 takes keyword arguments only and Rails 7.1's
  `RedisCacheStore` (rack-attack's store) fails at boot. Lift the pin with the Rails version that
  supports connection_pool 3.
- `config.active_support.cache_format_version = 7.0`. The 6.1 format is deprecated in 7.1 and gone
  in 7.2. Entries are readable both ways between 7.0 and 7.2, but not by 6.1: see the Release 2
  deploy note on rollback.
- Rails 7.1 reads `ENV['SECRET_KEY_BASE']` in every environment and rejects an empty string, so
  a blank value is dropped at boot (the `AppSecrets` rule) and the development and test blocks
  left `config/secrets.yml`; local environments use Rails' generated `tmp/local_secret.txt`.
- `yaml_column_permitted_classes` lists classes, not class names. 7.1 dumps YAML columns with
  `safe_dump`, which ignores names: an audited `Date` change on an order raised
  `Psych::DisallowedClass`. `spec/config/audit_yaml_serialization_spec.rb` guards the list. A
  Symbol or `ActiveSupport::Duration` in `audited_changes` would raise; nothing writes one today.
- `show_exceptions = :none` in test; `fixture_path` removed (there are no fixtures); the
  framework defaults spec dropped the removed `legacy_connection_handling` and
  `urlsafe_csrf_tokens` settings.
- `config.autoload_lib(ignore: %w[tasks templates])` adopted; `lib/` is now eager loaded too.
  The per-file ignores stay.
- Date formats: no `to_s(:format)` call sites remain, the detector found no bare `Time#to_s`, and
  the Chartkick chart data (keys become strings inside the gem) is keyed by strings everywhere.
- On dev (Docker): a changed file under `sites/<slug>/views/` is picked up without a restart, and
  public pages render through the `ext_site_wrapper` symlink.
- Declined `app:update` changes left for later: `enable_reloading` in place of `cache_classes`,
  `raise_on_missing_callback_actions`, `verbose_enqueue_logs`, `assume_ssl`, `RAILS_LOG_LEVEL`.

**2c. → 7.2**

1. Bump `rails ~> 7.2.0` and run `app:update`. Bump authlogic to 6.6, activeresource to 6.2,
   responders to 3.2 and simple_form to 5.4.
2. Remove `config/secrets.yml` and the `Rails.application.secrets` shim in
   `lib/required_secrets.rb` (`SECRET_KEY_BASE` is read natively), and update its spec.
3. Replace `ActiveRecord::Base.connection` with `with_connection` or
   `lease_connection` where it's easy.

**Done 2026-12-01** (Rails 7.2.3, authlogic 6.6.0, activeresource 6.2.0, responders 3.2.1,
simple_form 5.4.1; rack still 2.2; `load_defaults 6.1`; `new_framework_defaults_7_2.rb` fully
commented out). RSpec in CI mode and the full Cucumber suite are green. The 7.2 hop itself adds no migrations;
the release ships three (see the Release 2 deploy note).

- `config/secrets.yml` and the `Rails.application.secrets` fallback in `lib/required_secrets.rb`
  are gone. Production must supply `SECRET_KEY_BASE` in the environment or credentials.
- 7.2 removed `connection.migration_context`; `setup:wizard` and `setup:doctor` take it from the
  connection pool. The doctor rescued the error and would have called every database unreachable.
- **Join aliases.** 7.2 reads a table named in an order string as a reference to the association
  of that name. `Order#seats` points at `seat_assignments`, so `eager_load(seats: :seat)` ordered
  by `"seats.location"` aliased `seat_assignments` as `seats` and failed with an unknown column:
  the admin orders table sorted by Seats showed an error row. That sort has since been removed,
  and `OrdersDatatable` builds its sorts from ordering nodes, which are not scanned. `Order#seats`
  is the only association whose name collides with another table; do not add another without
  checking its eager-loaded, string-ordered queries.
- `ActiveRecord::Base.connection` became `with_connection` for one-shot queries. Other uses are
  left as they are.
- The flex pass and membership usage reports no longer change `sql_mode`. The flex pass report
  removed `ONLY_FULL_GROUP_BY` and never restored it, leaving a pooled connection relaxed for the
  life of the process. Its two monthly sums now carry no `ORDER BY`, so every report query is valid
  under the strict mode, and the specs assert that no report issues `SET sql_mode`.
- The `connection_pool` 2.x pin is still needed on 7.2, and `cache_format_version = 7.0` is
  accepted without a deprecation.
- Declined `app:update` changes left for later, on top of the 2b list:
  `config.active_record.attributes_for_inspect = [:id]` in production and the `:email` entry in
  `filter_parameters`.
- Noticed, not part of the upgrade: `Pledge#donation_pledge_order` names a class that does not
  exist.

**Release 2 deploy.** Before the window, run the `@javascript` Cucumber features
locally and do a full pass of §5 against the branch in Docker. Deploy with
`load_defaults 6.1`. `bin/deploy` runs three migrations: Active Storage's blob `checksum` becomes
nullable (the stock 7.0 update migration), `addresses` gains a `(last_name, first_name)` index for
the orders table's Name sort, and the single-column `last_name` index it replaces is dropped. On
dev's 115,000 addresses the index took 0.4 s to add.

Rollback is a code redeploy of Release 1 plus `bin/rails tmp:cache:clear`: Rails 6.1 cannot read
cache entries written in the 7.0 format (the rack-attack counters in Redis are short-lived and
expire on their own). Leave the three migrations applied; do not run `db:rollback`. The Release 1
code is unaffected by a nullable checksum, the composite index serves every lookup the old index
did, and nothing refers to either index by name. `db/schema.rb` on the Release 1 code will then
differ from the database by those lines, which matters only if a migration is run from that code.

**Defaults flips (after about a week's soak).** These are small deploys, each a few settings,
walking through `new_framework_defaults_7_0.rb` → `_7_1.rb` → `_7_2.rb`:

- `raise_on_open_redirects`. This is safe because 1b already fixed the referer
  redirect.
- `button_to_generates_button_tag`. Check `admin/analysis_helper.rb:148`.
- The rest of each file in small groups.
- **Last in 7.0's file: `key_generator_hash_digest_class`.** Add the SHA1→SHA256
  cookie rotator *in the same deploy* so nobody is logged out (R2). Flip it last
  because a code rollback past this deploy would sign everyone out. Remove the
  rotator a few batches later. (2026-12-25: now its own batch, 02b, ahead of
  the remaining 7.1 and 7.2 flips; see the batch table. Position to be
  confirmed.) (2026-12-26: no longer the last line of the 7.0 file.
  `automatic_scope_inversing` is held for 02f, and `load_defaults 7.0` would
  switch it on, so the bump to 7.0 moves to 02f as well. Bumping earlier
  would need an explicit `config.active_record.automatic_scope_inversing =
  false` in `config/application.rb`, as `has_many_inversing` has.)
- **`has_many_inversing` flip.** Deferred out of Release 1 (see 1d). Why: on
  Rails 6.1, `CollectionAssociation` dedups with `Set.new`, which is not
  identity-based. A record built with `order: x` and then saved (directly, or by
  `<<` on a persisted owner, which saves before the lookup) changes its `hash`
  from identity to id, the Set misses it, and `<<` appends the same object a
  second time: `total_paid` reads $10 for one $5 payment. Rails 7.0+ uses
  `Set.new.compare_by_identity`, so the flip is safe once on 7.2. Two effects are
  **not** the Set bug and still apply then: (1) `has_many :payments` is
  autosave (via `accepts_nested_attributes_for`), so any payment built with
  `order: x` is saved by `x.save!` even if never appended; (2) re-pointing a
  record to another owner never removes it from the first owner's in-memory
  target. `LineItem#order` (base class) has no inverse, so ticket line items
  never touch a collection; only service/adjustment/special-offer, donation,
  membership and flex-pass line items, payments, tasks and the
  Address/Theater/Performance `orders` collections invert. Readiness is measured
  with `HAS_MANY_INVERSING=1 bundle exec rspec` (the 2026-11-07 audit, session
  plan file, found about 90 failures in 45 files before the 1d hygiene; the
  residue is what remains). Pin these with specs at the flip:
  1. Double `Order` `after_save` with a new address (address autosave re-enters
     the order through `address.orders`): regression spec that a new order with a
     new address creates each task once, plus a comment on the association; no
     `autosave: false`.
  2. A `Membership` saved through the address's autosave
     (`membership_line_item.membership.address = address`): spec a membership
     purchase with a new address.
  3. Unsaved in-flight orders visible on the `Address` instance
     (`address.rb` `orders.select` helpers): spec checkout with a donation and
     `recent_orders`.
  4. `Order#total` (`payments.empty? ? total_due : total_paid`) flips to the SQL
     sum once a payment is built with `order:` on a persisted order: pin it.
  5. Membership and flex-pass in-memory targets (`membership_payments`,
     `flex_pass_payments`; `last_effective_date` on an unsaved row's nil
     `processed_on`).
  6. Chain-refund tender iteration (`earlier_chain_tenders`/`tender_offset`):
     spec two credit offsets refunded against one earlier-order tender.
  7. `spec/models/venue_spec.rb` "keeps a production with no dates as a next-up
     candidate": the `old_next_up` helper filters `venue.productions.to_a`, and
     with inversing on the productions created with `venue: venue` stay in that
     in-memory collection after `destroy`. Read `venue.productions.reload.to_a`
     in the helper (the app side already reloads). The only failure left in the
     1d readiness run.
- When a file is fully enabled, delete it and bump `load_defaults` (7.0, then
  7.1, then 7.2).

**Status 2026-12-26: 3 of 9 flips done** (flips 1 and 2 released in
`v2026.12c`, tagged 2026-12-21; flip 3 is on `release/2027-01a`).
`load_defaults` is still `6.1` (`config/application.rb:28`) and all three
`new_framework_defaults_7_*.rb` files still exist.

- **Flip 1/9** (`9e9419793`): the 7.0, 7.1 and 7.2 settings that govern
  features the app does not use, or that already matched its configuration.
- **Flip 2/9** (`533006adc`): `raise_on_open_redirects`,
  `button_to_generates_button_tag`, `apply_stylesheet_media_default = false`,
  `wrap_parameters_by_default`, the 7.1 `default_headers` (pinned by
  `spec/requests/default_headers_spec.rb`), the HTML5 sanitizer vendor and
  `multiple_file_field_include_hidden`. Every stylesheet link without a media
  now says `media: screen`, so printed pages are unchanged. The login
  return-to stores a path and ignores a stored URL on another host.
- **Flip 3/9** (2027-01a): the remaining 7.0 and 7.1 settings that do not
  touch cookies or signed messages, transactions, serialization formats or
  association inversing. All are pinned in
  `spec/config/framework_defaults_spec.rb`, which also pins the held-back
  settings at their current values.
  - `partial_inserts = false`: an INSERT names every column instead of only
    the changed ones. No table in `db/schema.rb` has a generated column or a
    function default (Rails leaves a generated column out of an INSERT in
    any case), no model sets `ignored_columns`, and for every model the
    value a new record holds for an untouched column is the database
    default, so the stored rows are the same. The check ran against a
    database loaded from `db/schema.rb`, which does not record triggers; it
    has none. The production database was not inspected: before the deploy,
    look at `information_schema.TRIGGERS` and at `EXTRA` in
    `information_schema.COLUMNS` there.
    One thing changes for later deploys. `bin/deploy` migrates first and
    restarts Passenger and Resque only after the health check and the asset
    precompile, so the old code runs against the new schema for that whole
    stretch. During it, old processes name every column they loaded at
    boot: after a migration that drops or renames a column, each of their
    INSERTs into that table fails until the restart (before, only an INSERT
    that had assigned the column), and after a migration that changes a
    column default they keep writing the old default (before, they left the
    column out and the row got the new one). Rule for later batches (02d
    has a migration): a column is dropped or renamed in the release after
    the one whose code stops using it, with `ignored_columns` in between,
    and a changed default is not relied on until the restart. This release
    is not affected: the processes running during its deploy are the
    earlier code.
  - `hash_digest_class = SHA256` (`ActiveSupport::Digest`, was SHA1): used
    for `fresh_when`/`stale?` ETags, view fragment cache digests, relation
    cache keys, and cache keys too long for the store. The app uses none of
    the first three, and its `Rails.cache` keys are short and built with
    `Digest::MD5`/`Digest::SHA256` directly, so no cache entry is lost.
  - `raise_on_assign_to_attr_readonly = true`: no model or gem in the bundle
    declares `attr_readonly` or a counter cache.
  - `belongs_to_required_validates_foreign_key = false`: a required
    `belongs_to` (90 of them) is validated when its foreign key is nil or
    has changed, no longer on every save. An update no longer loads each
    parent to validate it. A row whose parent has since been deleted can be
    saved again as long as the foreign key is not touched; before, that
    save failed with "must exist".
  - `generate_secure_token_on = :initialize`: the app has no
    `has_secure_token`; Active Storage's blob key is the only user.
  - `add_autoload_paths_to_load_path = false` and `log_file_size` (100 MB,
    development and test only) are set in `config/application.rb`: Rails
    reads both during boot, before `config/initializers` run.
    `spec/lib/hud_table_formatter_spec.rb` required an `app/lib` file by
    name; that line is gone. `lib/` stays on the load path. Production's log
    is unchanged: `config/environments/production.rb` builds its own logger
    (ten files of 100 MB), which does not read `log_file_size`.
  - Timing: nothing loads `ActiveRecord::Base` before `config/initializers`
    have run (checked in test, in test with eager loading, and in a
    production boot), so the Active Record lines take effect from the
    defaults files. The `action_controller` finding below does not extend
    to them.
  - Rollback is a revert of the commit; nothing is written in a new format.
- **Finding: `action_controller` settings belong in `config/application.rb`.**
  rails-jquery-autocomplete loads `ActionController::Base` during
  `Bundler.require`, and Rails copies `config.action_controller.*` onto it
  before `config/initializers` run. The same line in a defaults file (or any
  initializer) has no effect. `raise_on_open_redirects` is therefore set at
  `config/application.rb:37` and stays commented in the 7.0 file. This is the
  same shape as the 1d authlogic finding, and it applies to every later
  `action_controller` setting, forgery-protection settings included.
  Middleware-level configuration (`force_ssl`, `ssl_options`, `session_store`,
  the content security policy) is not affected.
- **Never to be set:** `allow_deprecated_parameters_hash_equality` and
  `allow_deprecated_singular_associations_name` (7.1 file, lines 40 and 86)
  raise a deprecation on 7.2 when assigned; `disable_to_s_conversion` is not
  read by 7.2. They stay commented and go when the file is deleted.
- **To be confirmed in 02e:** `use_big_decimal_serializer` (7.1 file, :98)
  and `commit_transaction_on_non_local_return` (:227) also raise a
  deprecation on 7.2 when assigned or read
  (`activejob-7.2.3.2/lib/active_job.rb:52`,
  `activerecord-7.2.3.2/lib/active_record.rb:347`); 7.2 behaves as if both
  were on. They probably join the list above.
- **Still commented, 7.0 file:** `key_generator_hash_digest_class` (:26),
  `automatic_scope_inversing` (:53). (`raise_on_open_redirects` at :66 is
  set in `config/application.rb`.)
- **Still commented, 7.1 file:**
  `run_commit_callbacks_on_first_saved_instances_in_transaction` (:70),
  `use_big_decimal_serializer` (:98), `message_serializer` (:143),
  `use_message_serializer_for_metadata` (:156),
  `before_committed_on_all_records` (:196), `default_column_serializer` (:204),
  `marshalling_format_version` (:215),
  `run_after_transaction_callbacks_in_order_defined` (:222),
  `commit_transaction_on_non_local_return` (:227) and
  `cache_format_version = 7.1`. (`add_autoload_paths_to_load_path` and
  `log_file_size` are set in `config/application.rb`.)
- **Still commented, 7.2 file:** `enqueue_after_transaction_commit` (:35),
  `yjit` (:70).
- **Signed messages, not only cookies.** `key_generator_hash_digest_class`
  changes the derived keys for the session cookie, every signed or encrypted
  cookie and `Rails.application.message_verifier`; `message_serializer` and
  `use_message_serializer_for_metadata` change the format of signed messages
  and their purpose/expiry envelope. The cookie rotator (R2) covers cookies
  only. A signed token issued before those flips (a `generates_token_for` link,
  a signed form value) stops verifying after them, so they are scheduled where
  no feature depends on a token older than a day, and they share one batch.
- Flips 4 to 9 are grouped in the batch table below. That grouping is drawn
  from the settings still commented out; it is provisional and may change
  when each flip is prepared.

---

### Release 3: Rails 7.2 → 8.1 · ~2 days + defaults flips

*Not started (2026-12-25).* On working branch `rails-8.1`, cut from the open
release batch and merged as one batch (see "Branch discipline" above and the
batch table below). `load_defaults` stays at `7.2`.

Already clear for 8.1 in `Gemfile.lock`: authlogic 6.6.0 and audited 5.8.0
allow Active Record `< 8.2`, exception_notification 5.0.1 allows `< 9`, and
cucumber-rails 3.1.1 allows railties `< 9`. To settle on the branch: the
`connection_pool ~> 2.5` pin (`Gemfile:9`), rspec-rails 8, and image_processing
2 as its own PR. `rack ~> 2.2` stays (R13).

**3a. → 8.0**

1. Bump `rails ~> 8.0.0` and run `app:update`. Bump rspec-rails to 8; cucumber-rails 4 is
   optional. Review each `app:update` diff by hand as in 2a. It will offer again the changes
   declined at 7.1 and 7.2 (`assume_ssl`, `force_ssl` lines in `production.rb`,
   `filter_parameters`, the content security policy template); by then the app sets each of
   those itself, so decline the overwrites.
2. Confirm that nothing still pulls a `< 8` constraint
   (`bundle exec gem dependency`).
3. Fix new deprecations until CI is green.

**3b. → 8.1**

1. Bump `rails ~> 8.1.0`, run `app:update` and fix the deprecations.

**Release 3 deploy.** This is the same pre-flight as Release 2. 8.0 is stepped through, not
deployed: the 8.0 and 8.1 commits release together as one batch. Deploy with `load_defaults 7.2`,
then flip the 8.0 and 8.1 defaults in small deploys and bump `load_defaults`
to 8.1.

**3c. Ruby 3.4.** Ship it in its own window after Release 3 has soaked, then
apply any remaining YJIT and GC tuning. It repeats the host checklist under
1c's **Deploy** with 3.4 in place of 3.3.12.

---

### Release batches, early 2027: the 8.1 move and application changes

*Proposed 2026-12-25. Batch names are provisional: a batch is named for the
month it is opened and gets the next free letter.*

The rest of the upgrade shares its release batches with a set of application
changes. They are listed here because they touch the same files and settings
as the upgrade (the session store, `production.rb`, the rack-attack
initializer, the job dashboard mount, CI) and because their specs become part
of the upgrade's regression net. They are specified in their own PRs.

**Rules for the stream.**

- About one batch a week. Each release follows "Every production deploy" above:
  a weekday daytime (in practice a morning, before the box office opens) with
  no on-sale, opening or show that night, scheduler paused, queues drained,
  MySQL dump and `storage/` snapshot, then the smoke checklist (§5).
- **One cause per batch for anything that touches cookies, sign-in or
  transport.** The transport switch, the sign-in batch, the transport batch
  and the cookie digest flip each release separately, so a report of "I was
  signed out" has one candidate. The same rule already applies to authlogic
  changes (R3) and to the digest flip (R2).
- A framework version step never shares a batch with an application change.
  The 8.1 batch and the Ruby 3.4 batch each carry nothing else.
- A batch with a schema migration carries only that one migration, and the
  migration is forward-compatible with the previous batch's code (R12).
- Batches that change Resque jobs get the usual pause and drain (R11).
- `master` is merged into the open batch before anything else whenever
  something has reached `master` directly, as releases.md requires.

**Work items**, by title: order actions (PR #160) and order-page tidy-up;
report mails and report file handling; CSV cell formatting; seat request
handling and Change Seating; pass code handling and on-sale rules; production
pages; sign-in changes; account mail flow; transport settings; admin route
verbs and the job dashboard; rate-limit rules; browser policy (report-only);
seating quickview removal; CI and documentation.

**Proposed batch order.**

| Batch | Application changes | Upgrade work | Isolation / gate |
|---|---|---|---|
| `2027-01a` (open) | Already on the branch: idle-account deactivation with its migration, the user form fix, the attendee export fix. Added: PR #160 (order actions), the order-page tidy-up, CI additions | This document. Flip 3/9: `partial_inserts`, `hash_digest_class`, `raise_on_assign_to_attr_readonly`, `belongs_to_required_validates_foreign_key`, `generate_secure_token_on`, `add_autoload_paths_to_load_path`, `log_file_size` | Merge `master` in first. Not held for later items |
| `2027-01b` Groundwork | Report file handling; seat request handling, step 1; transport settings, step 1 (switch off); browser policy, report-only; rate-limit rules; production pages; seating quickview removed | — | Starts a week of measurement: rate-limit log lines, the policy report log, one export of each family. The operator turns the transport switch on mid-week |
| `2027-01c` Staff-visible | Report mails; CSV cell formatting; order actions (route verbs); job dashboard | None (the settings once listed here went out in 01a as flip 3/9, except `automatic_scope_inversing`, now in 02f) | Tell staff beforehand. The dashboard is checked live before the transport batch |
| `2027-01d` Sign-in | Sign-in changes | None | Alone. Two or three days of normal logins before the next batch |
| `2027-02a` Transport | Transport settings, step 2 (HSTS at one hour) | None | Alone. `curl` checks straight after the deploy |
| `2027-02b` Cookie digest | — | `key_generator_hash_digest_class` with the SHA1→SHA256 cookie rotator, `message_serializer`, `use_message_serializer_for_metadata`; `load_defaults` stays at 6.1 (the bump to 7.0 is in 02f) | Alone, after sign-in and transport have settled. A code rollback past it signs everyone out (R2). Position to be confirmed |
| `2027-02c` Seats | Change Seating; seat request handling, step 2 | None | Needs the 01b measurements. Compare a week of reserved-seat sales with a normal week |
| `2027-02d` Codes and on-sale | Pass code handling (the batch's only migration); on-sale rules; seat request handling, final step if 02c was quiet | None | Data check re-run on the morning of the release |
| `2027-02e` Remaining 7.x flips | — | Transaction and callback settings; serialization settings (`default_column_serializer`, `marshalling_format_version`, `use_big_decimal_serializer`, `cache_format_version = 7.1`); `enqueue_after_transaction_commit` and `yjit`; remove the 02b cookie rotator | Payment paths: run the R4 checks |
| `2027-02f` Inversing | — | `has_many_inversing` with its seven pinning specs, and `automatic_scope_inversing`; `load_defaults 7.0`, `7.1`, then `7.2`; delete the three defaults files | Alone: it changes payment collections in memory |
| `2027-03a` Rails 8.1 | — | 3a and 3b: the 8.0 commit and the 8.1 commit; rspec-rails 8; `connection_pool` pin reviewed; `load_defaults` held at `7.2` | Alone. Release 2's pre-flight. About a week's soak |
| `2027-03b` 8.x defaults | — | 8.0 and 8.1 defaults flips, `load_defaults 8.1`; image_processing 2; Dependabot configuration revisited (version updates on or off); dependency-audit baseline trimmed | Small groups, as for 7.x |
| `2027-03c` Ruby 3.4 | — | 3c, with the 1c host checklist | Alone |
| `2027-03d` Close-out | Account mail flow; manual pages and release note; static-analysis CI job; transport settings tidy-up | None | The account mail flow may ride any earlier non-isolated batch after 02b. HSTS increases are `server.yml` edits and need no batch |

Fourteen batches; at one a week from the first week of January that runs into
early April 2027.

**Alternative order.** Move 02e, 02f, 03a and 03b ahead of 02c. Gain: 8.1
arrives about two weeks earlier, and the seats and codes batches are tested
once, on 8.1. Cost: those two batches release four weeks later, and the
version step runs without their specs. Nothing in 02c or 02d depends on the
Rails version, so the table's order is the default; the choice is the
owner's. If the calendar has to shrink, 02e can follow 03a, taking the
`load_defaults 7.1`/`7.2` bumps and the file deletion with it (8.1 then
deploys on the older `load_defaults`); the inversing flip itself should not
move.

**Where the application changes meet the upgrade.**

- **SSL and host settings.** The transport batch sets `force_ssl` and
  `ssl_options` in `production.rb` from a `server.yml` switch, so turning it
  off is an edit and a restart. Nginx is the only proxy in front of Passenger
  (Q9). `assume_ssl` (declined at 7.1, 2b) stays unset unless the host check
  shows Rails does not see the request scheme. Transport lands before the 8.1
  batch so the two have separate causes, and so the 8.0 `app:update` SSL lines
  for `production.rb` are a plain decline. What the transport batch depends on
  in the Nginx site file (the request scheme Passenger is given, the port 80
  server block) joins the 1c host checklist, so a replacement host repeats it
  (R6).
- **Cookie and session defaults flips.**
  `config/initializers/session_store.rb` takes its cookie options from the
  same switch and states `same_site: :lax` (the 6.1 default already in effect
  since 1d). Four changes can sign users out or change the session cookie:
  the transport switch, the sign-in batch, `force_ssl`, and the digest flip.
  Each has its own batch, in that order. The digest and message-serializer
  flips also change signed tokens (see the status notes under "Defaults
  flips"), so 02b is placed where no feature depends on a signed token older
  than a day.
- **CSRF handling.** `urlsafe_csrf_tokens` and SameSite shipped in 1d; no 7.x
  defaults file holds a pending CSRF setting. Any forgery-protection setting
  goes in `config/application.rb`, not an initializer (the load-order finding
  under "Defaults flips"). The main layout emits the token tag
  (`app/views/layouts/application.html.haml:23`) and so does the production
  site wrapper layout (Q10). After each `app:update`, check that no
  forgery-protection line was added to an initializer.
- **Content security policy initializer.** The report-only policy is set in
  `config/initializers/content_security_policy.rb` in 01b. The configuration
  API is the same from 7.2 to 8.1, so the policy carries over unchanged;
  decline the template the 8.0 `app:update` offers. Reports collected across
  the 8.1 batch show whether 8.x changes any emitted markup. An enforcing
  policy is a later project.
- **Job dashboard mount and the Sinatra/rack pin.** The dashboard is
  `Resque::Server` mounted at `config/routes.rb:37`. Sinatra 3.2.0 requires
  `rack ~> 2.2` (`Gemfile.lock:557`), so `rack ~> 2.2` stays pinned through 8.1
  (R13, Q1). Nothing about the mount gets easier after 8.1, so the job
  dashboard change lands first (01c) and its request specs then cover the
  dashboard across both version steps. Major versions of rack, sinatra,
  resque and connection_pool wait until Rack 3 is taken up as its own
  project; a Dependabot pull request proposing one is closed.
- **rack-attack and Rails rate limiting.** rack-attack 6.8.0 does not depend
  on the Rails version; its store is a `RedisCacheStore`
  (`config/initializers/rack_attack.rb:4`), which is why `connection_pool` is
  pinned to 2.x. Every rate-limit rule in these batches sits on that store,
  so their specs must exist before the pin is reviewed at 03a. Controller
  `rate_limit` is available already (Rails 7.2), but it counts by
  `request.remote_ip` in the Rails cache store while rack-attack counts by
  `req.ip` in its own store. These batches keep one mechanism, rack-attack;
  `rate_limit` stays a later simplification (§6). The `cache_format_version`
  flip (02e) costs at most one counting window.
- **Authentication generator and authlogic.** The sign-in changes are built on
  authlogic 6.6.0, which already allows 8.1, and are isolated as R3 requires.
  The account mail flow uses `generates_token_for` (7.1), with no token
  column. Rails 8's authentication generator is not used; replacing authlogic
  remains the longer-term option in §6.
- **`app:update` at 8.0 and 8.1.** Besides the SSL and policy items above, it
  will offer `filter_parameters` changes. The app keeps its own filter list,
  so that diff is a decline too. New keys go in `server.yml`, secrets through
  `AppSecrets`.
- **Jobs, mail and audit records.** Report jobs change in 01b and 01c (R11).
  Mailed links are built from `host`, `host_protocol` and `sub_uri` in
  `server.yml`; confirm `host_protocol` is `https` in production before the
  first link mail. History entries write plain types only, so
  `yaml_column_permitted_classes` (2b) needs no new class.
- **CI additions.** The new jobs sit beside the existing zeitwerk, eager-load,
  RSpec, Cucumber and production precompile steps. The dependency audit starts
  from a baseline grouped by the upgrade that clears each entry; the baseline
  is trimmed in 03b. Dependabot is set to grouped security updates only
  (`.github/dependabot.yml`, 2026-12-26); a Rails-major pull request it opens
  before 03a is closed. **Revisit the Dependabot configuration once 8.1 has
  released (03b):** whether to turn on weekly version updates, how to group
  them, and which majors to hold back.
  The Redis service image is pinned to a major version. The static-analysis
  job joins at close-out.
- **Smoke checklist additions.** Each batch adds its rows to
  `docs/runbooks/upgrade-smoke-checklist.md` in the PR that makes them true:
  sign-in, transport (`curl -sI` on the login URL), job dashboard, report
  mails, Change Seating, scanner and webhook rate limits, the policy report
  log. 02b adds: a user signed in before it is still signed in after it. The
  "Patron login" rows are reworded to the user roles that exist.

---

### Follow-ups (separate projects, not blocking)

- Host: act on the stress test of the Linux VM, and decide whether production
  moves to a dedicated machine in 2027 (Q6, R6). A new machine repeats the
  host steps in 1c's deploy checklist.
- Lift the sass-embedded `< 1.98` cap, which was only needed on the old macOS
  host (R5).
- money 7 / money-rails 2+, redis 5 + mock_redis, resque 3, and the Stripe gem beyond
  11.x (replace stripe-ruby-mock or bump it).
- Rack 3, once the Passenger version supports it.
- The optimizations in §6.

## 5. Per-release smoke checklist

The working checklist, with routes and what to look for, is
[`docs/runbooks/upgrade-smoke-checklist.md`](runbooks/upgrade-smoke-checklist.md).
Summary:

Public: browse productions → select performance → GA purchase → reserved-seat
purchase with seat picker → Stripe test card + 3DS → confirmation email renders
with correct dates/times → theater-user login and account page → flex pass and
membership purchase → donation.

Box office/admin: staff login → order entry and payment → exchange with price
differential → refund → reseating → seat map editor (Konva pack) →
DataTables grids with filters → address autocomplete → cocoon nested forms →
reports and CSV exports (spot-check date columns) → house counts →
`/admin/resque` (Resque::Server behind basic auth; the row changes with the
job dashboard batch, see §4) → iCal export → membership card render.

Ops: `rake setup:doctor`, the Resque workers and scheduler running, the Stripe
webhook arriving, exception mail delivered, and no new deprecation warnings in
`log/production.log` (also check `log/test.log` from the release branch's suite run).

The 2027 batches add rows for sign-in, transport, the job dashboard, report
mails, seating and rate limits. They are listed under "Smoke checklist
additions" in §4 and enter the working checklist with the batch that makes
each one true.

## 6. Benefits of upgrading

### Security and maintainability
- Security patches again (Rails 8.1 until ~Oct 2027; Ruby 3.4 until ~Mar 2028),
  which matters for a payment-taking system handling patron PII.
- Removes ~15 dead or abandoned gems, and esbuild (1c) has replaced the
  webpack 4/Babel toolchain;
  a smaller dependency surface, faster `bundle`/`yarn install` and deploys.
- Unblocks current versions of the rest of the ecosystem (rspec-rails 8,
  exception_notification 5, active_storage_validations, and others) and future hires'
  familiarity.

### Performance (mostly free)
- **YJIT** (Ruby 3.3+/3.4): typically a 15–30% speedup for Rails request
  throughput. It helps the ERB/HAML-heavy admin pages and report generation.
- Rails 7.1+ ships faster ActiveRecord query building, per-request memory
  improvements, and a much faster `assets:precompile` now that esbuild has
  replaced webpack 4.
- **`load_async`** (7.0+): the analysis dashboards and house-management
  reports that issue several independent queries per page can run them in
  parallel.

### Codebase optimizations the upgrade enables
- **Reports and exports:** `in_order_of` (7.0) replaces hand-rolled `ORDER BY FIELD(...)` SQL such as
  `app/datatables/membership_datatable.rb:4`.
- **N+1 detection:** `strict_loading` (6.1+, improved in 7.x) on the
  order/line-item/seat-assignment graph during checkout and exports. It turns
  silent N+1s into test failures you can fix with `includes`.
- **Data hygiene:** `normalizes` (7.1) for email/phone on `Address`/`User`
  can take over parts of `Address#regularize!` (`before_validation`) and makes
  duplicate-matching queries normalize their inputs the same way.
- **PII protection:** Active Record Encryption (7.0) for sensitive patron
  fields, with deterministic mode where you need lookups.
- **Tokens:** `generates_token_for` (7.1) for signed, expiring links
  (password resets, ticket/claim links, email unsubscribes) without token columns.
- **Rate limiting:** controller `rate_limit` (7.2, so available now) for login
  and checkout, complementing or simplifying parts of `rack-attack`. It counts
  by `request.remote_ip` in the Rails cache store, so adopt it only as a
  replacement for a rack-attack rule, not beside one (§4).
- **Parameters:** `params.expect` (8.0) to tighten the 18 `params.permit!`
  admin actions incrementally.
- **Error reporting:** the `Rails.error` reporter (7.0+) gives one hook for
  exception_notification plus the scattered `rescue` blocks in reports and
  jobs.
- **Health check:** the built-in `/up` endpoint (7.1) gives `bin/deploy` a proper
  smoke target instead of curling the login page. If adopted, exempt it from
  the per-address limits and decide whether the HTTPS redirect covers it.
- **Authentication, longer term:** Rails 8's `has_secure_password` +
  `authenticate_by` + authentication generator could eventually replace
  authlogic + scrypt. Not needed for the upgrade, but it removes a gem that
  historically lags Rails releases. The 2027 sign-in changes stay on authlogic
  (§4).
- **Background jobs, longer term:** ActiveJob continuations/`perform_all_later`
  exist, but Resque works fine. Don't migrate ~60 job classes as part of this.

## 7. Open questions (answer before the relevant phase)

1. **Passenger:** runs under Nginx (answered 2026-11-19; `passenger_ruby` is set
   in `/etc/nginx/sites-available/stagemgr`, see 1c's deploy checklist). Version answered 2026-11-30: Phusion Passenger
   6.2.1, running Ruby 3.3.12 since the Release 2026-11e deploy. Confirm
   against Passenger's release notes that 6.2.1 supports Rack 3 before lifting
   the `rack ~> 2.2` pin (R13); the pin stays through the upgrade regardless,
   for Sinatra 3 in `Resque::Server`. Nginx is the only proxy in front of
   Passenger (Q9).
2. **Ruby on the box:** answered 2026-11-19. rbenv in `/home/deploy/.rbenv` on an
   x86_64 Linux cloud VM (4 vCPU / 8 GB), user `deploy`, checkout at
   `/home/deploy/stagemgr`; 3.3.12 is installed alongside 3.2.11. Under 3.3.12
   `Gemfile.lock` is `BUNDLED WITH 2.5.22`, the default bundler of Ruby 3.3.12, so
   nothing extra needs installing.
3. **Node/yarn on the box:** answered 2026-11-19. Node 22.23.4 and yarn 1.22.22,
   system-wide in `/usr/bin` (no nvm, no Homebrew). Both satisfy the esbuild
   build.
4. **MySQL and Redis on the box:** exact versions. MySQL 8.0 went EOL in April 2026;
   8.4 LTS is the forward path (independent of Rails).
5. **Process supervision:** answered 2026-11-30. The Resque workers and
   scheduler are started by `script/resque-worker` and `script/scheduler`, which
   run `bundle exec rake` from the checkout and so take their Ruby from the
   rbenv shim and `.ruby-version`. The box's startup scripts load the rbenv
   shims too, so the workers come up on 3.3.12 both from `bin/deploy` and after
   a reboot.
6. **Production host:** what the stress test of the 4 vCPU / 8 GB VM shows, and
   whether production moves to a dedicated machine in 2027 (undecided). See R6.
7. **Backups:** how `storage/` (ActiveStorage, local disk) and MySQL are backed up
   today, for pre-deploy snapshots.
8. **Legacy layouts:** are the facebook/orders/none/performances layouts (which
   reference missing formtastic CSS) still reachable? Delete them if not. Any
   that stay are kept in step with the main layout (§4).
9. **Proxies and plain http:** answered 2026-12-25. Nginx is the only proxy in
   front of Passenger; there is no load balancer or CDN ahead of it. Nothing
   reaches the app over plain `http://`. Still to read off the box before the
   transport batch, from `/etc/nginx/sites-available/stagemgr`: the request
   scheme Passenger is given, and the port 80 server block.
10. **CSRF meta tag in the production layout:** answered 2026-12-25. The
    production site wrapper layout (the `ext_site_wrapper` symlink target,
    outside this repository) already emits the CSRF meta tag in `<head>`, as
    the in-repo main layout does (`app/views/layouts/application.html.haml:23`).

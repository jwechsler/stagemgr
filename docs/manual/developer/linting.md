# Linting and CI Checks

Two GitHub Actions workflows run on every PR, on every push to a release
branch and on every push to `master`:

| Workflow | Job | Checks |
|---|---|---|
| Test (`.github/workflows/test.yml`) | `rspec-cucumber` | The RSpec and Cucumber suites |
| Lint (`.github/workflows/lint.yml`) | RuboCop | Ruby style, against `.rubocop.yml` |
| | HAML lint | Views, against `.haml-lint.yml` and its baseline |
| | Dependency audit | `Gemfile.lock`, against the published gem advisories |

The three Lint jobs do not load the application. Each installs only its own
tool, so they run beside the test suite and finish in a minute or two.

## RuboCop

```sh
bundle exec rubocop                    # everything
bundle exec rubocop app/models/order.rb
```

`.rubocop_todo.yml` holds the offenses that existed when RuboCop was adopted.

## HAML lint

```sh
bin/haml-lint                          # every .haml file: app/views and sites
bin/haml-lint app/views/orders/show.html.haml
```

Use the binstub; `bundle exec haml-lint` crashes (the comment in
`bin/haml-lint` says why). CI runs the same version of haml-lint, with the same
configuration, over the same files, so a clean local run is a clean CI run.

### The baseline

The views carried about 4,100 messages when the check was added. They are
recorded in `.haml-lint_todo.yml`: for each linter, the list of files that are
not yet clean for it. The configuration is in three files:

| File | Holds |
|---|---|
| `.haml-lint_base.yml` | The settings: excluded directories and linter options |
| `.haml-lint_todo.yml` | The baseline. Generated; do not edit by hand |
| `.haml-lint.yml` | Nothing of its own: it inherits the other two, and is what a plain `bin/haml-lint` and CI read |

A file on a linter's list is not checked by that linter; every other file is.
So:

- a new view is checked by every linter;
- an existing view is checked by every linter it already passes;
- a view on a linter's list can still gain messages from that linter without
  failing the job. haml-lint's baseline is per file, not per message. Its
  `RuboCop` linter counts as one linter, so a file on that list is skipped for
  all of the Ruby style checks.

### Shrinking the baseline

**The baseline only shrinks.** A plain `bin/haml-lint <file>` reports nothing
for the messages the baseline records, and `--auto-correct` leaves them alone
for the same reason. To see and fix them, lint the view with the settings
alone:

```sh
bin/haml-lint -c .haml-lint_base.yml app/views/orders/show.html.haml      # every message in the view
bin/haml-lint -c .haml-lint_base.yml -a app/views/orders/show.html.haml   # fix the [Correctable] ones
```

Check the rendered page after an automatic correction, and fix the remaining
messages by hand. When you touch a view, do this rather than leaving it on the
lists, then regenerate the baseline:

```sh
bin/haml-lint --auto-gen-config --auto-gen-exclude-limit 10000
git diff .haml-lint_todo.yml
```

Regenerating ignores the existing baseline and writes a new one from the
current state of the views. The limit matters: past that many files, haml-lint
turns a linter off altogether (its default is 15), and new files would no
longer be checked by it. 10,000 is far more views than the application has, so
every entry stays a list of files.

Review the diff before committing. Expect a new date in the header, lower
`Offense count` comments, and removed file lines. An added file line means a
view has gained messages since the last baseline; those are to be fixed, not
recorded. Finish with a plain `bin/haml-lint`, which must report no messages.

## Dependency audit

[bundler-audit](https://github.com/rubysec/bundler-audit) compares
`Gemfile.lock` with the [Ruby advisory database](https://github.com/rubysec/ruby-advisory-db),
which the job downloads on each run. The job therefore can start failing with
no change to the repository, when an advisory is published for a gem already
in the bundle. To run it locally:

```sh
gem install bundler-audit:0.9.3
bundle-audit update                    # fetch the advisory database
bundle-audit check
```

It is installed on its own rather than through the Gemfile: it reads
`Gemfile.lock` and never loads the application.

`.bundler-audit.yml` lists the advisory ids the check skips. Those are the
advisories that were already open when the check was added, grouped by gem
with the upgrade that resolves each group.

### When the audit fails

1. Read the report: it names the gem, the advisory and the versions that fix
   it.
2. **Update the gem** to a fixed version (`bundle update <gem>`), run the
   suites, and open a PR. This is the normal outcome.
3. Only when no fixed version exists yet, or the fix needs an upgrade that is
   already planned, add the advisory id to `.bundler-audit.yml` under a comment
   naming the gem, what will resolve it, and the date it was added.

**Entries are removed as upgrades land.** A PR that updates a gem also deletes
that gem's ids from `.bundler-audit.yml`; `bundle-audit check` passing with the
entries removed confirms the update cleared them.

## Dependabot security updates

Dependabot (GitHub's dependency service) opens a pull request when a fixed
version exists for a gem, JavaScript package or GitHub Action with a published
advisory. `.github/dependabot.yml` groups those fixes into one pull request per
ecosystem and keeps routine version updates off. The feature itself is switched
on in the repository's settings (Dependabot alerts, Dependabot security updates
and grouped security updates).

Two things follow from how GitHub runs it:

- **The file is read from the default branch.** A change to it takes effect
  when the release that carries it reaches `master`.
- **Its pull requests target `master`.** Change the base to the open release
  branch before merging, so the fix ships with the batch
  ([Releases](releases.md)). Treat one as a hotfix only when it cannot wait.

A Dependabot pull request that updates a gem should also delete that gem's ids
from `.bundler-audit.yml`, as any other gem update does. It may propose a major
version (for example where an advisory has no fix in the current series);
close those that belong to a planned upgrade.

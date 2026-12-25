# spec_guard

**Know when a change removes or weakens your specs.**

A green suite does not tell you that a spec was deleted, skipped or emptied. That happens easily when coding agents write the code: the quickest way to pass a failing spec is to weaken it.

Ask what your branch did to them:

```console
$ bundle exec spec_guard diff --all --base main
spec/models/order_spec.rb
  2:1   N  “refuses an order over the credit limit” lost 1 assertion   [proof/weakened]
  6:1   N  “refuses a closed account” is gone from this file   [proof/removed]

compared with 4f2c1a9be07d: 2 notices to review
```

There is nothing to tag or configure, and it never loads your app, so it needs no Rails and no database.

## Install

```ruby
# Gemfile
gem "spec_guard", group: :development, require: false
```

It needs Ruby 3.3 or later, and git.

## Go as far as you need

Each step works on its own. Stop at the first one that is enough.

| Step | You do | You learn |
| --- | --- | --- |
| [1. Cover the whole suite](#1-cover-the-whole-suite) | Run one command | Which specs were removed, skipped, or lost assertions |
| [2. Guard the specs you care about](#2-guard-the-specs-you-care-about) | Tag an example | That it changed in any way |
| [3. Write down what your app promises](#3-write-down-what-your-app-promises) | Add a sentence for each promise | That a promise has no working spec, or was reworded |
| [4. Plan before you build](#4-plan-before-you-build) | Write the promises first | What is still to build |

## 1. Cover the whole suite

`diff --all` compares every example in your working copy with an earlier revision. It tells you when one was removed, lost assertions, or lost a case from the list it loops over, if that list is written in the same file. It also tells you when one is now skipped or left out, even if only on a condition. That includes assertions and skips in a helper method or a `before` block of the same file. An example or group that is newly focused is reported too, because RSpec may then run nothing else. It says nothing about new examples, other edits, or an example that moved whole to another file.

`--base main` compares with the point where your branch left `main`. The default is your last commit.

A notice is something for a person to look at, so `diff` exits 0. Add `--strict` to exit 1 instead. To leave an example out, tag it `guard: false`.

**What it cannot see:** `diff` reads your specs one file at a time, and never runs them. A change in another file, such as a factory, a support helper or a shared example, is not reported. Nor is a constant or matcher that is changed in a neighbouring group, or a change to the app that makes a spec pass for the wrong reason. `--all` counts the assertions that are written down. It does not notice an assertion that is still there but can no longer fail, such as one inside a `rescue`. Guard the example, as in step 2, to hear about any edit.

## 2. Guard the specs you care about

Some specs matter enough that you want to hear about any change to them, such as an expected value that went from 100 to 1000. Tag those:

```ruby
it "refuses an order over the credit limit", guard: true do
  expect(order.submit).to be(false)
  expect(order.errors).to include(:credit_limit)
end
```

You can also tag by line number, with `spec_guard tag spec/models/order_spec.rb:12`. A tag on a `describe` or `context` guards every example inside it. Without `--all`, `diff` reports only the guarded examples.

`diff` also follows what a guarded example depends on in its own file: `let`, `subject`, hooks, helper methods, matchers, constants, shared groups, and any loop or condition around it. One change there can reach many examples, so you get one notice for it:

```
spec/models/order_spec.rb
  4:3   N  `let(:account)` changed: 12 guarded examples depend on it   [setup/changed]
```

The tag is ordinary RSpec metadata, so `rspec --tag guard` runs just those examples.

## 3. Write down what your app promises

A guarded example says what must stay true. It does not say why, or what else was promised. A **capability doc** does. It lists the promises that one part of your app makes, called **clauses**, and names the spec files that prove each one. Do this for every part, and you have a guarded spec of your whole application.

You never edit these files by hand. Write the clause, tag the example that proves it, and let `sync` record the file:

```console
$ bundle exec spec_guard add orders "An order never exceeds the credit limit."
orders#I1  An order never exceeds the credit limit.
Tag the example that proves it: guard: "orders#I1"

$ bundle exec spec_guard tag spec/models/order_spec.rb:12 'orders#I1'
spec/models/order_spec.rb:12 is tagged orders#I1

$ bundle exec spec_guard sync
orders#I1: + spec/models/order_spec.rb

$ bundle exec spec_guard check
1 capability, 1 clause — no offences
```

That wrote `docs/capabilities/orders.md`:

```markdown
---
status: built
intent:
  - id: I1
    clause: An order never exceeds the credit limit.
    evaluations:
      - spec/models/order_spec.rb
---
# Orders

## History

- 2026-12-25 — added: I1.
```

`check` fails when a clause has no proof, when the example that proves it is empty or skipped, when it sits in a shared group that nothing includes, or when a tag names a clause that does not exist. `diff` now also reports clauses that were reworded or deleted, and history that was rewritten.

You can write the tag as `guard: "orders#I1"` or `intent: "orders#I1"`; they mean the same. One example can prove several clauses: `guard: %w[orders#I1 orders#I2]`. Tag the example, not the group around it.

`check` covers written clauses only. An example with `guard: true` names no clause, so `diff` is what protects it.

### When a promise changes

```bash
bundle exec spec_guard supersede 'orders#I1' "An order can exceed the limit once." --why "Finance asked for it."
```

The old clause stays on record, marked as superseded, and the new one gets a new id. Every command that changes a promise or a status adds its own history entry, with your `--why` if you give one. Here the command also lists the examples to change and retag.

## 4. Plan before you build

A capability doc can also say what you intend to build. Agree on the promises, and on the cases that will prove them, before any code exists:

```console
$ bundle exec spec_guard add cancellations "A buyer can cancel an unshipped order." --status shaping
$ bundle exec spec_guard plan 'cancellations#I1' spec/models/cancellation_spec.rb "cancels an unshipped order"
$ bundle exec spec_guard plan 'cancellations#I1' spec/models/cancellation_spec.rb "refuses a shipped order"
$ bundle exec spec_guard status cancellations planned
```

`plan` names the spec file in the doc, and writes each case as an example with no body, which RSpec reports as pending:

```ruby
RSpec.describe "Cancellation" do
  it "cancels an unshipped order", guard: "cancellations#I1"
  it "refuses a shipped order", guard: "cancellations#I1"
end
```

`spec_guard proofs cancellations` then shows what is left to build:

```
cancellations (planned)

  I1  A buyer can cancel an unshipped order.
      spec/models/cancellation_spec.rb — 2 tagged examples, 2 to write
        :4  cancels an unshipped order    to write
        :5  refuses a shipped order       to write
```

When the work is done, run `spec_guard status cancellations built`. It refuses while a clause has no proof, a case is empty or skipped, or `check` would fail for any other reason. After that, `check` holds the doc to it.

To change something that is already live, run `spec_guard status orders amending` first, then `add` or `supersede`. Until a clause is merged you can still `reword` it, or `remove` it if the plan is dropped. "Merged" means on a main branch: the default branch of `origin` or `upstream`, or one named `main` or `master`.

### When two branches change one doc

Each command adds a line at the end of the history, so the second branch to merge gets a conflict. Settle it by running your commands again:

1. See what your branch did to the doc: `git diff main...HEAD -- docs/capabilities`.
2. Keep the doc from `main`, whole.
3. Run each of your commands again, such as `status`, `add`, `supersede`, `retire` and `history`.
4. If a clause of yours now has another id, move its examples to that id before you run `sync`. Otherwise they count as proof of the other branch's clause:

   ```bash
   bundle exec spec_guard tag spec/models/order_spec.rb:12 'orders#I3' --replace 'orders#I2'
   ```

5. Run `sync`, `check` and `diff --base main`.

| Status | Means | A clause with no proof |
| --- | --- | --- |
| `shaping` | A draft | is allowed |
| `planned` | Agreed, not built yet | is allowed |
| `built` | Live (the default) | is an offence |
| `amending` | Live, and being changed | is a warning |
| `deprecated` | Withdrawn | is allowed |

If you also write plans as documents, `--plan docs/plans/cancellations.md` records the path in the doc's history.

## In CI

```yaml
- uses: actions/checkout@v5
  with:
    fetch-depth: 0 # diff needs the history
- run: bundle exec spec_guard diff --all --base origin/main
- run: bundle exec spec_guard check # from step 3 on
```

From step 3 on, run both. `check` stays green when a clause goes from two proofs to one, and `diff` reports it.

## Commands

| Command | What it does |
| --- | --- |
| `diff` | Report the specs that a change removed or weakened |
| `tag FILE:LINE [CLAUSE]` | Guard the example on that line |
| `check` | Check that every written clause is proven |
| `proofs [SCOPE]` | List the examples that prove each clause |
| `add CAPABILITY TEXT` | Write a new clause, and its doc if there is none |
| `plan CLAUSE FILE TEXT` | Plan a case that will prove a clause, as an empty example |
| `supersede CLAUSE TEXT` | Replace a clause, keeping the old one on record |
| `retire CLAUSE` | Withdraw a clause, keeping it on record |
| `reword CLAUSE TEXT` | Change a clause that is not merged yet |
| `remove CLAUSE` | Take out a clause that is not merged yet |
| `sync [CAPABILITY]` | Write each clause's `evaluations:` from the tags |
| `status CAPABILITY STATUS` | Set the status of a capability |
| `history CAPABILITY TEXT` | Add an entry to a capability's history |

`spec_guard <command> --help` lists the options. `check`, `diff` and `proofs` take `--format json`. Each command exits 0 when all is well, 1 when a check failed, and 2 when it could not run.

## Settings

All optional, in `.spec_guard.yml`:

```yaml
all: false              # true: `diff` always covers the whole suite
specs: spec             # where the specs are
docs: docs/capabilities # where the capability docs are
tag: guard              # guard or intent: what `tag` writes for a clause
require_plan: false     # true: an amending doc must name its plan
```

## With coding agents

The gem does not need any of this. The [`examples`](examples) folder has a starting point to copy and change:

- [`skills/capabilities`](examples/skills/capabilities/SKILL.md) teaches an agent to write clauses, prove them, and read what `diff` reports.
- [`skills/capturing-capabilities`](examples/skills/capturing-capabilities/SKILL.md) has the agent interview you about a feature you already have, and write its doc.
- [`claude_code/settings.json`](examples/claude_code/settings.json) stops Claude Code from editing the capability docs by hand, so that it has to use the commands. Change the path if you change `docs`. A script can still get round it; `diff` reports what matters if one does.

```bash
mkdir -p .claude/skills
cp -r "$(bundle show spec_guard)/examples/skills/." .claude/skills
```

## Development

`bundle install`, then `bundle exec rake` runs the specs and RuboCop.

## License

MIT. See [LICENSE](LICENSE).

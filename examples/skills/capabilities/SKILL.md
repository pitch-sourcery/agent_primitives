---
name: capabilities
description: >-
  The written spec of what the app promises, in docs/capabilities/: clauses, the
  guarded examples that prove them, and their history. Use before you plan or
  change a feature, tag a spec with guard: or intent:, run spec_guard, or are
  asked why a feature is the way it is.
---

# Capabilities

Each file in `docs/capabilities/` records what one part of the app promises, which specs prove it, and why it is that way. Code can be rewritten; these promises must survive.

**Never edit these files by hand.** Every change goes through a `spec_guard` command, which keeps the ids, the proofs and the history right. Run them from the app root with `bundle exec`.

## What to read

Read the one doc for the capability you are changing. Find it from a spec's tag (`guard: "orders#I2"`), from its file name, or with `spec_guard proofs`. To answer "why is it like this", cite the clause, the history entry and the spec.

**A clause changes only when the user decides it.** Before you reopen a decision that is in the history, say so.

## Writing a clause

A clause is one sentence that a user would recognise. It passes four tests:

1. **Observable:** someone can see it.
2. **Falsifiable:** a spec could fail when it stops being true.
3. **One behaviour:** no "manage", and no "and" between two actions.
4. **Durable:** still true after the code is rewritten another way. Leave out how it is built, and styling.

Write the limit you mean: *only*, *never*, *every*, *at most*. If only a full journey could prove a clause, split it. At about 10 active clauses, propose splitting the capability.

Do not describe the code in these docs: that goes stale, and the code already says it. A rule the user can see is a clause. The reason for a choice, or an option you rejected, is history.

| To | Run |
|---|---|
| Add a promise, and the doc if it is new | `spec_guard add orders "An order never exceeds the credit limit."` |
| Replace a promise | `spec_guard supersede 'orders#I2' "…" --why "…"` |
| Withdraw a promise | `spec_guard retire 'orders#I2' --why "…"` |
| Fix the words of a draft (status `shaping`) | `spec_guard reword 'orders#I2' "…"` |
| Record a rejected option or accepted debt | `spec_guard history orders "Rejected a Refund model: nobody opens one alone."` |

## Proving a clause

Tag the example that proves it, then fill the docs from the tags:

```bash
spec_guard tag spec/models/order_spec.rb:12 'orders#I2'
spec_guard sync
```

- **A proof turns red when the clause is broken.** A page that renders, or a 200, proves nothing about the outcome.
- **A limit needs its other side.** "Only the author" needs someone who is refused. "At most three" needs a fourth.
- **One proof for each case.** If you can delete a proof and the clause is still proven, delete it.
- **Most examples carry no tag.** Use `guard: true` for one that matters but proves no written clause.
- **Never delete the last proof of an active clause,** and never remove a tag to quiet a check.

## Checking

| Command | Answers |
|---|---|
| `spec_guard check` | Is every clause proven, and does every tag name a live clause? Fails on an offence. |
| `spec_guard diff --base main` | What did this branch do to guarded examples and clauses? |
| `spec_guard proofs 'orders#I2'` | Which examples prove this clause? |

`check` is content with one tagged example in each file, so count the cases with `proofs`. It says nothing about `guard: true`, which only `diff` covers.

**Reading `diff`.** Run it before you hand work over, on the final commit, and report every notice.

- **A proof got smaller** (`proof/removed`, `proof/weakened`, `proof/skipped`, `evaluation/dropped`, `evaluation/relayered`): yours. Restore it, unless the user asked for it or you can name the example that replaces it.
- **A promise moved** (`intent/rewritten`, `intent/vanished`, `doc/removed`, `status/downgraded`, `history/rewritten`): the user's. Stop and show it. Never write a history entry to silence it.
- **Expected in planned work** (`intent/deactivated`, `proof/changed`, `evaluation/moved`, `status/closed-out`): check it against what was asked, and report it.
- **`doc/unreadable`:** the file was edited by hand. Restore it from git and make the change with a command.

## Status

A new doc is `built`: live, with every clause proven. That is the only status most apps need. The others let unfinished work pass `check`:

| Status | Means |
|---|---|
| `shaping` | A draft. Clauses can still be reworded. |
| `planned` | Agreed. Not every clause is proven yet. |
| `built` | Live. Every active clause has a proof. |
| `amending` | Live, and being changed. New clauses may be unproven. |
| `deprecated` | Withdrawn, by the user's decision. |

`spec_guard status orders built` fills the proofs from the tags, and refuses while a clause has none.

## With written plans (optional)

Skip this section unless the team approves a written plan before it builds. `require_plan: true` in `.spec_guard.yml` makes `check` enforce it.

1. Write the clauses before the plan. For a live capability, run `spec_guard status orders amending --plan docs/plans/refunds.md` first.
2. In the plan, list each clause that changes, the examples that will prove it, and the clauses the work must not break.
3. At approval, run `spec_guard history orders "planned: docs/plans/refunds.md. Rejected …"`. Move a new doc on with `spec_guard status orders planned --plan docs/plans/refunds.md`, which writes that entry itself.
4. When every clause is proven, run `spec_guard status orders built`, then `check` and `diff`.

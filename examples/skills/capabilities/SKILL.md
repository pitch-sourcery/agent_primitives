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
| Fix the words of a clause that is not merged yet | `spec_guard reword 'orders#I2' "…"` |
| Take out a clause that is not merged yet | `spec_guard remove 'orders#I2' --why "…"` |
| Record a rejected option or accepted debt | `spec_guard history orders "Rejected a Cancellation model: nobody opens one alone."` |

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
| `spec_guard diff --all --base main` | What did this branch do to the specs and the clauses? |
| `spec_guard proofs 'orders#I2'` | Which examples prove this clause? |

`check` is content with one tagged example in each file, so count the cases with `proofs`. It says nothing about `guard: true`, which only `diff` covers.

**Reading `diff`.** Run it before you hand work over, on the final commit, and report every notice.

- **A proof got smaller** (`proof/removed`, `proof/weakened`, `proof/skipped`, `proof/unused`, `setup/weakened`, `evaluation/dropped`, `evaluation/relayered`): yours. Restore it, unless the user asked for it or you can name the example that replaces it.
- **A promise moved** (`intent/rewritten`, `intent/vanished`, `doc/removed`, `intent/revived`, `status/downgraded`, `history/rewritten`): the user's. Stop and show it. A history entry does not excuse it.
- **Expected in planned work** (`intent/deactivated`, `proof/changed`, `setup/changed`, `evaluation/moved`, `status/closed-out`): check it against what was asked, and report it.
- **`setup/…`** is about a `let`, a hook or a helper that guarded examples in the same file use. Check that each of them can still fail for the same reason. A change in another file is not reported, so read those yourself.
- **`spec/invalid`:** the file is not valid Ruby. Fix it and run `diff` again.
- **`spec/focused`:** take the focus off again. With it, RSpec may run nothing else.
- **`doc/unreadable`:** the file was edited by hand, or a merge kept both sides of a clause. Restore it from git and make the change with a command. After a merge, follow "Merging" below. If the fault was in the earlier revision, compare the clauses yourself.

## Merging

Every command adds a line at the end of the history, so two branches that change one doc conflict there. Do not join the two versions by hand:

1. See what your branch did to the doc: `git diff main...HEAD -- docs/capabilities`.
2. Keep the doc from the main branch, whole.
3. Run each of your commands again, in order: `status`, `add`, `supersede`, `retire`, `history`. A clause of yours can get a new id.
4. Move each example of a clause with a new id: `spec_guard tag spec/models/order_spec.rb:12 'orders#I3' --replace 'orders#I2'`. If you leave this out, the example counts as proof of the other branch's clause, and nothing will report that.
5. Only then run `spec_guard sync`, `spec_guard check` and `spec_guard diff --base main`.

## Status

| Status | Means |
|---|---|
| `shaping` | A draft. Clauses can still be reworded. |
| `planned` | Agreed. Not every clause is proven yet. |
| `built` | Live. Every active clause has a proof. A new doc starts here. |
| `amending` | Live, and being changed. New clauses may be unproven. |
| `deprecated` | Withdrawn, by the user's decision. |

## Planning a change

The doc is the intent to build: the promises, and the cases that will prove them, agreed before the code.

1. **Write the clauses.** For a new capability, `spec_guard add cancellations "…" --status shaping`. For a live one, `spec_guard status orders amending`, then `add` or `supersede`.
2. **Plan every case that will prove them.** After `supersede`, first run the `tag` commands that it prints: a planned case moves the lines. `spec_guard plan 'cancellations#I1' spec/models/cancellation_spec.rb "refuses a shipped order"` writes an empty example and names its file in the doc. Give each case one home, in the kind of spec that can fail for the right reason.
3. **Show the user** `spec_guard proofs cancellations`, with the clauses the work must not break. Wait for their approval. Until then, `reword` and `remove` change a clause.
4. **At approval,** run `spec_guard status cancellations planned --why "Rejected …"`. A doc that is `amending` stays so: record the rejected options with `spec_guard history`.
5. **Build.** Fill in each empty example and see it fail before you make it pass. `spec_guard proofs cancellations` lists what is still to write. Do not drop a planned case without asking.
6. **Close out.** Run `spec_guard status cancellations built`, which refuses while a case is empty, skipped or missing. Then run `check` and `diff`.

If the plan is dropped, run `spec_guard remove` for each new clause. That brings back a clause it was going to replace. Then restore the status.

If the team also writes plans as documents, add `--plan docs/plans/cancellations.md` to the `status` commands. `require_plan: true` in `.spec_guard.yml` makes `check` insist on it.

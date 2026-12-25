---
name: primitives
description: >-
  The record of what the app promises, in docs/primitives/: its format, intent
  clauses, proofs and intent tags, and the steps at planning, building and
  close-out. Use before you read or edit anything under docs/primitives/, tag
  a spec with intent:, run agent_primitives evals, guard or proofs, or are
  asked why a feature is the way it is.
---

# Primitives

`docs/primitives/` records what each capability promises, which specs prove it, and which decisions shaped it. Code can be rewritten; these promises must survive.

## What to read

Read at most three files: `index.md`, the one capability doc, and `compilation.md`. Find the capability from a spec's tag (`intent: "comment_threads#I2"`), from the file name in `capabilities/`, or from the index. To answer "why is it like this", cite the clause, the provenance line and the spec.

Who may change what:

- **`compilation.md` belongs to the user.** Propose a change; never edit it.
- **Intent clauses** change only by the user's decision.
- **`## Provenance` is append-only.** Correct a wrong line with a new one.
- **`evaluations:`, `status:`, `## Shape` and `index.md`** are yours to keep true, at the steps below.

## A capability doc

Templates are in `references/templates.md`. The front matter holds `status`, `plan` (only while `amending`) and `intent`. The body holds `## Shape` and `## Provenance`, and no other section.

**A clause** is one sentence that a user would recognise. It passes four tests:

1. **Observable:** someone can see it.
2. **Falsifiable:** a spec could fail when it stops being true.
3. **One behaviour:** no "manage", and no "and" between two actions.
4. **Durable:** still true after the code is rewritten another way. How it is built goes in Shape. Styling goes nowhere.

Write the limit you mean: *only*, *never*, *every*, *at most*. If only a full journey could prove a clause, split it. If two clauses differ only in the layer that proves them, join them.

**Ids are never reused or renumbered.** To replace a clause, add a new id, and give the old one `superseded_by: [ I5 ]` and `superseded_on:` (never `on:`, which YAML reads as `true`). To withdraw one, add `retired_on:`. Do it in the commit that retags or deletes its examples. Before any plan that cites it is approved, a clause may simply be edited.

**Shape** holds only what the code does not show and `compilation.md` does not say. Do not describe methods or files there: that text goes stale.

**Provenance** is one line for each event (planned, built, amended, refactored, backfilled), with the plan's path and any rejected option or accepted debt. Leave out who did it, what was run and how it went.

**The index line** is `<name> — <status> — <outcome>. Owns: <models>.` The outcome must tell this capability from its neighbours.

**Names:** `capabilities/` is flat. Name a file for its resource, or `<domain>_<behaviour>`. Renaming one means retagging its specs.

**When to split:** about 10 active clauses, 3 spec files on one clause, or 150 lines. The user approves a split.

## Status

| Status | Means | Becomes this |
|---|---|---|
| `shaping` | A spec is being written | When a spec creates the doc |
| `planned` | An approved plan. Not every clause is built yet. | At approval |
| `built` | Live. Every active clause has a proof. | At close-out |
| `amending` | Live, and a plan is changing it. Has `plan:`. | In the edit that adds the plan's first clause |
| `deprecated` | Withdrawn | By the user's decision |

An unproven clause on a `built` doc fails the check, and nothing excuses it. Write the spec.

## Planning

1. Read the index and `compilation.md`. If the right approach breaks a constraint there, stop and say so.
2. **Find the one capability this plan changes.** Work across two is two plans. A large one can take several plans.
   - It exists: read its provenance first. Do not reopen a recorded decision without saying so.
   - It is new: create the doc and its index line.
   - The feature exists but has no doc: run `capturing-primitives`, then come back.
3. **Write the clauses before the plan.** On a `built` doc, set `status: amending` and `plan:` in the same edit.
4. **Put the Intent impact block in the plan.** Changed clauses come first. Give each case one home, in the layer your testing conventions give it:

   ```markdown
   **Intent impact:**

   - **I5** Only the author can delete a comment — **new**
     - `spec/policies/comment_policy_spec.rb`
       - permits: the author
       - denies: another member, a reader
   - **I4** Anyone can delete a comment — **superseded by I5**
   - **I1** A reader can reply to any comment — **unchanged — regression contract**
     - `spec/system/comment_threads_spec.rb` (exists)
   ```

   A plan that changes no behaviour lists the clauses it must not break, and says `no intent delta`.
5. **At approval,** set a new doc to `planned` (a doc that is `amending` stays so), add one `planned` provenance line with the rejected options, and update the index. With `no intent delta`, a `built` doc stays `built` and gets no line. If the plan is dropped, take its clauses out and restore the status.

## Proofs

Tag the example that proves a clause, never its group:

```ruby
it "denies another member", intent: "comment_threads#I5" do
```

- **A proof turns red when the clause is broken.** A page that renders, or a 200, proves nothing about the outcome.
- **A limit needs its other side.** "Only the author" needs someone who is refused. "At most three" needs a fourth.
- **One proof for each case**, in the layer that owns it. A second layer earns a tag only if it could fail while the first passes. If you can delete a proof and the clause is still proven, delete it.
- **Most examples carry no tag.**
- **When you move, merge or delete a tagged example,** keep every case the clause needs. Never delete the last proof of an active clause, and never remove a tag to quiet a check.

## The commands

Run them from the app root, with `bundle exec`.

| Command | Answers |
|---|---|
| `agent_primitives evals` | Is every active clause on a built doc proven, and does every tag point at a live clause? Fails on a finding. |
| `agent_primitives guard --base <ref>` | What did this change do to promises that already existed? Prints notices and never fails. |
| `agent_primitives proofs --since <ref>` or `'<name>#I2'` | Which examples prove each clause? |

`evals` counts files, not cases: one tag satisfies a file. Use `proofs` to count the cases against the plan. All three always print something, so **no output means the command did not run**. Try once more, then report it as unverified.

**Reading `guard`:**

- **A proof got smaller** (`proof/removed`, `proof/weakened`, `evaluation/dropped`, `evaluation/relayered`): yours. Restore it, unless the plan or a duplicate you can name explains it.
- **Intent moved** (`intent/rewritten`, `intent/vanished`, `doc/removed`, `status/downgraded`, `provenance/rewritten`): the user's. Stop and show it. Never write a provenance line to silence it.
- **Planned change** (`intent/deactivated`, `proof/changed`, `evaluation/moved`, `status/closed-out`): check it against the plan and report it.
- **`doc/unreadable`:** fix the front matter and run it again.

## While you build

Before each commit, run `proofs --since HEAD` and compare it with the Intent impact block. If you changed a tagged spec, run `guard --base HEAD` too.

## Close-out

1. Fill `evaluations:` from specs that exist, carry the tag and have run. Compare the cases with the Intent impact block. A missing case is written now. If a regression-contract example needed its assertions changed, behaviour moved: say so.
2. Run `evals`, `guard --base <branch point>` and `proofs --since <branch point>`, and act on them as above.
3. When every active clause has its proof and `evals` is clean for this doc, set `status: built` and remove `plan:`. **If a later slice still owes a clause, leave the status** and name the proven clauses in provenance: `evals` says nothing about a missing proof on a `planned` doc. If it is not clean, report why.
4. Read `## Shape` against the code you changed, and correct it.
5. Append one provenance line, and update the index line.
6. Report the notices that wait for the user, and any change you propose to `compilation.md`.

**When finished work is changed later,** decide first. If the code did not do what a clause says, it is a bug: fix it and leave the clause. If the user wants something different from the clause, it is a change of intent: replace the clause, retag its proofs, and add an `amended` line.

## Health check

When asked to check the tree, run `evals`, then look for what it cannot see: clauses that join two promises, proofs that would not fail, index lines that could describe two capabilities, `amending` docs whose plan was abandoned, and Shape that no longer matches the code. Report them. The user decides anything that changes what a clause means.

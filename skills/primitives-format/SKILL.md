---
name: primitives-format
description: >-
  The format of the primitives tree under docs/primitives/ — layout, reading
  contract, ownership and write points, capability doc frontmatter, intent
  clauses and their lifecycle, evaluations, append-only provenance, size limits.
  Use before reading or editing any file under docs/primitives/, and whenever
  another skill cites a section of the format.
---

# Primitives (docs layout)

**Announce:** "I'm using the primitives-format skill."

These rules apply to the **default** primitives tree: **`docs/primitives/`**
beside a Rails app. Write points: `planning-with-primitives`,
`closing-out-primitives`, `backfilling-primitives`; everything else:
`maintaining-primitives`.
One-time setup: **`bootstrapping-primitives`**.

The tree holds the four primitives that outlive generated code:

| Primitive | Where it lives |
|-----------|----------------|
| **Intent** — what the system must do and why | `intent:` clauses in each capability doc's YAML frontmatter |
| **Compilation** — architecture generated code compiles into | Generic Rails shape: the app's own conventions. App-specific: `compilation.md` |
| **Evaluations** — executable proof behaviour survived change | `evaluations:` on each clause, naming the RSpec files that prove it |
| **Provenance** — lineage of decisions and rejected alternatives | `## Provenance` section, append-only |

Intent and evaluations live in **frontmatter, not prose**, because a machine
must read them: **`agent_primitives evals`** checks that every active clause
on a `built` doc is proven and every proof points at a live clause. Shape and
provenance stay prose — they are for humans.

## Layout

Fixed — no other file types.

```
docs/primitives/
  SCHEMA.md          # Co-owned contract (agent + human)
  index.md           # One line per capability + status — the only entry point
  compilation.md     # App-wide constraints. Human-owned.
  capabilities/      # One file per capability: intent + evaluations in frontmatter,
                     # then ## Shape and ## Provenance
```

**No topic pages, synthesis pages, or hubs.** Content that does not answer
"what must this do / what constrains it / where is it proven / why is it this
way" has no home here.

## Reading contract

No agent loads more than **three files**: `index.md` + the **one** target
capability doc + `compilation.md`. Cross-links between capability docs are for
humans; no workflow requires following one. Do not read other capability docs
unless the work explicitly spans a second named capability. Sole exception:
the maintainer's **`lint`** operation reads the whole tree by design.

### Finding the right capability

Three routes, cheapest first:

1. **From a spec** — the tagged example names it: `intent: "comment_threads#I2"`.
2. **From code, by grep** — `ls capabilities/ | grep comment`. Filenames carry
   the app's resource names and domain prefixes (§ Style).
3. **From `index.md`** — the entry point, and the only route when the
   capability owns no single resource.

Route 3 is also how you judge *"does this work span a second capability?"* —
so each `index.md` line must distinguish its capability from its neighbours;
a vague line is what produces a duplicate doc.

## Ownership and write points

- **`compilation.md`** — **Human-owned.** Every agent that reads the tree
  reads it (the implementing agent deliberately reads nothing here — constraints
  reach it via excerpts pasted into its dispatch prompt), agents propose
  amendments as review findings, and **never edit it directly** (exception:
  the drafting step of `bootstrapping-primitives`, which ends with human edit).
- **`intent:` clauses** — Human-co-owned: clauses transcribe the user's answers
  to requirements-gate or brainstorm questions. Written or amended only by the
  planning workflows (the requirements spec seeds,
  `planning-with-primitives` confirms/amends), a `backfilling-primitives` pass
  (after the human confirms a read-back), or the execution revision loop when
  the **user's** revision changes intent (`closing-out-primitives` § When finished work is revised).
  Never silently rewritten by an implementing agent — every amendment traces to an
  explicit user decision, which **`agent_primitives guard`** reports as
  `intent/rewritten` when one does not
  (`running-primitives-checks` § What a change did to the record).
- **`## Shape`** / **`evaluations:`** / `status:` — Agent-maintained at the
  defined write points: brainstorm (seeds the doc: `status: shaping`, rough
  Shape), planner (Shape; `status: planned` at final approval, or `built` →
  `amending` plus `plan:` in the edit that adds or supersedes the first
  clause on a `built` doc), `backfilling-primitives` (`status: built`, the index line,
  `evaluations:` from already-existing tagged specs), execution (close-out:
  `evaluations:`, `status: built` from `planned` or `amending`, removing
  `plan:`; revision loop: `evaluations:` sync when a fix moves or adds spec homes), maintainer agent
  (update — including human-directed deprecation — lint, structural
  changes).
- **`## Provenance`** — **Append-only.** Never edit or delete an entry; a wrong
  entry gets a correcting entry. `agent_primitives guard` reports an edited
  entry as `provenance/rewritten`: provenance is the trace every other notice is
  discharged against, so it is the one part of the tree whose loss costs you the
  ability to audit the next change.
- **`index.md`** — Stays in sync: update in the same change that adds or
  renames a doc. Each line reads
  **`<name> — <status> — <outcome>. Owns: <models or resources>.`**
  The outcome must **discriminate** — a reader deciding between two
  capabilities can tell them apart without opening either — and `Owns:` is the
  grep bridge when the filename is not a resource name (§ Style).

  ```markdown
  - `comment_threads` — built — readers reply to comments and see them nested. Owns: Comment.
  - `billing_plan_changes` — built — owners switch plan mid-cycle with proration. Owns: Subscription, Invoice.
  ```

## Capability doc format

Frontmatter carrying intent and evaluations, then two fixed H2 sections in this
order — fixed order is what makes docs traversable without search:

```markdown
---
status: shaping | planned | built | amending | deprecated
plan: docs/plans/YYYY-MM-DD-<feature>.md   # only while amending
intent:
  - id: I1
    clause: A reader can reply to any comment.
    evaluations:
      - spec/system/comment_threads_spec.rb
  - id: I4
    clause: Threads never nest deeper than 3 levels.
    superseded_by: [ I5, I6 ]
    superseded_on: 2026-09-18
---
# Capability name

## Shape
## Provenance
```

There is **no `## Intent` or `## Evaluations` section** — the clause and the
specs that prove it are one record in frontmatter, so they cannot fall out of
step. There is **no `specs:` key** either; `agent_primitives evals` derives
the reverse index from every clause's `evaluations`.

The key is **`superseded_on:`**, not `on:` — YAML resolves a bare `on` to the
boolean `true`, so an `on:` key silently loses its date.

Skeletons: `references/templates.md` in the `maintaining-primitives` skill.

### Intent clauses

- **`id:`** — stable (`I1`, `I2`, …), assigned once, **never renumbered or
  reused**; provenance entries and old plans reference them.
- **`clause:`** — **one sentence, in outcome terms.** Write the quantifier you
  mean — *any*, *every*, *never*, *only* — because it is what the evaluations
  must cover (`tagging-intent` § What counts as proving
  a clause).

#### What is and is not a clause

A clause is acceptable only when **all four** hold:

1. **Observable** — names an outcome a user or caller can see, not an internal
   arrangement.
2. **Falsifiable** — a spec can go red when it stops being true. "Replies appear
   nested under their parent" can fail; "threading feels natural" cannot.
3. **One behaviour** — one action, one outcome. No umbrella verb (*manage*,
   *handle*, *support*, *administer*), no `and` joining two actions.
4. **Durable** — still worth stating after the implementation is rewritten in a
   different shape.

Run the fourth first: intent is the primitive that **outlives generated code**,
so anything a rewrite would invalidate was never intent — that one question
disposes of architecture, technology choices, and task lists.

None of the following is a clause:

| Not a clause | Why | Where it belongs |
|---|---|---|
| "Comments use a `parent_id` self-join" | How the code is arranged; a rewrite invalidates it | `## Shape` |
| "Use Turbo Streams for replies" | A constraint on implementation, not a promise | `## Shape`, or `compilation.md` if app-wide |
| "Notifications move into a concern" | Nothing observable changes, so nothing could go red | `## Shape` if it leaves a constraint worth respecting; otherwise **nothing** — a refactor is git's business |
| "Overdue invoices are shown in red", "the form uses the card layout" | Styling, not behaviour — a restyle invalidates it, and its only proof is a class assertion (the app's testing conventions) | Nothing — the markup is the record; restate as behaviour if one hides inside ("overdue invoices are listed first") |
| "Threading feels natural", "the page is fast" | Not falsifiable — no spec can fail | Drop it, or restate as a measurable outcome |
| "Add a comments controller" | A work item, ephemeral by design | The plan's task list |
| "A member can manage their comments" | Several promises in one sentence; no example proves the whole | Split per action (below) |
| "Blank titles are rejected" | Rails' promise, not the app's | Nothing |
| "Renders the reply form" | The suite transcribed into the tree; a clause is a promise, not an example | The spec |

**Splitting an umbrella:**

| Instead of | Write |
|------------|-------|
| A member can manage their comments | A member can post a comment / can edit their own comment / can delete their own comment |
| Billing handles plan changes correctly | An owner can change plan mid-cycle / A proration line appears on the next invoice |

A focused clause is proven by a focused example at the layer that owns it; a
broad one has no home but a wide system spec, which fights the budget and the
app's testing conventions and lands on the
~3-evaluation tripwire below. **A clause you cannot prove without a journey
spec is usually a clause that has not been split yet.**

**The other bound — a clause is not a spec.** Scope words *sharpen* a clause,
they do not split it: "Only the author can edit an article" is one promise even
though proving it takes a permit case and a deny case at two layers. If a split
yields clauses no user would state separately, or that differ only by which
layer proves them, it has gone too far — the ~10-clauses-per-capability ceiling
is what says so. Split by what the product promises, never by what one example
can assert.

#### Lifecycle

- **Superseding:** add `superseded_by: [ I5 ]` and `superseded_on: YYYY-MM-DD`
  to the old clause, and add the new clause with a **new** id. Never delete the
  old entry — tombstones are how a future agent learns a cap existed, why, and
  why it went. `retired_on:` covers a clause withdrawn with no replacement.
  Write the tombstone in the commit that retags or deletes the old clause's
  examples, never before it and never after it. With the tombstone first,
  `agent_primitives evals` reports `tag/unresolved` for each example that
  still carries the old id. With the retag first, it reports
  `evaluation/untagged` for the old clause's rows.
- **Draft stage:** clauses not yet referenced by any approved plan may simply
  be edited in place; the supersession mechanics bind once a plan referencing
  them is approved.

### Shape

Deltas only — constraints specific to this capability that are **not**
derivable from the app's own conventions and **not** stated in `compilation.md`. Link,
don't repeat.

### Evaluations

Each **active** clause carries `evaluations:` — the RSpec files that prove it.
System specs are the browser evaluations. The named spec file must carry a
matching **`intent:` metadata tag** (below); a path alone is a claim, the tag
is the proof.

**The row has to be earned, not just filled.** `agent_primitives evals`
checks only that the link is well-formed — clause exists, file exists, tag
present. Whether the tagged examples would actually go red if the clause
stopped being true is judgment: a clause with a green row that proves nothing
is worse than a bare clause, which at least fails honestly. The test and its
three common failures — asserting the affordance instead of the outcome,
proving one case where the clause claims a quantifier, proving it at a layer
that cannot hold it — are in **`tagging-intent`**
§ What counts as proving a clause.

A clause often lists **several files across several layers** — the permission
in a policy spec, the denial in a request spec, the journey in a system spec.
That is coverage of one clause, not duplication of one test; the app's testing
conventions for which spec layer owns a behaviour make it mandatory for
anything with an authorization side. The brake is **necessity**: an evaluation
you could delete while leaving the clause fully proven is padding, and comes
off the row.

Coverage is a **`built`-status obligation, and it is total**: every active
clause on a `built` doc names a spec, or `agent_primitives evals` fails.
`shaping` and `planned` docs for new work have none by design.

There is **no way to annotate a clause into being excused** — an unproven
clause on a built capability is a gap in the capability, not a nuance of the
record. Either write the spec, or the clause is not yet `built`: split it out,
leave the doc `planned`, or state in provenance that the behaviour shipped
untested and expect a red run until it isn't.

**`amending`** is a shipped capability that a plan is changing. It goes
`built` → `amending` in the edit that writes the plan's first new or
superseding clause, and `plan:` names the plan. At
close-out it goes back to `built` and `plan:` comes off, in one edit. Rows
the doc already has stay fully enforced. Its new clauses have none until
close-out, so `evals` reports them, and the tags pointing at them, as
warnings rather than failures. Tags on a `planned` doc's rowless clauses warn
the same way. The status is set, never inferred from provenance: `evals`
reads provenance only to check that a `planned` line is there
(`running-primitives-checks` § Checked mechanically). A plan that stops before close-out gets a provenance line saying
why, then `status: built` without `plan:`.

### Tagging the proof

The spec example that proves a clause carries its id as `intent:` RSpec
metadata — on the example, never on the group — as **`tagging-intent`**
describes, and **`running-primitives-checks`** covers the commands that check
the tag is there, placed, and pointing at a live clause.

### Checked mechanically

Three CLI commands keep this record honest — **`agent_primitives evals`**,
**`agent_primitives guard --base <ref>`**, and **`agent_primitives proofs`** —
and **`running-primitives-checks`** holds their reference, the guard notice
taxonomy, and the silent-CLI protocol, while **`tagging-intent`** holds the tags
they read.

### Provenance

One line per **event** (shaped, planned, built, amended, revised, refactored,
backfilled, confirmed, deprecated) — not per edit. Each line: date, what
happened, link to the plan or PR, and rejected alternatives or knowingly
accepted debt when there were any. Multi-line entries are a lint finding.

**Every line earns its place with a future reader** deciding whether to change
the code. Decisions, rejected alternatives, and accepted debt pass. Mid-task
process does not — how the work got done is git's job:

| Keep out | Why |
|----------|-----|
| Review iteration counts, task counts, fix-pass tallies | Changes no future decision |
| Who or what agent did the work, which skill or subagent ran | Not a property of the capability |
| Commands run, suites passed, lint status | `evaluations:` and CI are where proof lives |
| Progress narration ("started X", "continuing Y", "blocked then unblocked") | Only events land — a thing that happened and stayed true |
| Restated intent clauses or Shape bullets | Already above in the doc |

The same test governs the whole tree: **`intent:` clauses**, **`## Shape`**, and
**`compilation.md`** hold only what a future reader must know to change the
code correctly. Process, status chatter, and anything derivable from the code
or the app's own conventions has no home here.

## Size discipline

Lint tripwires.

| Limit | Finding when exceeded |
|-------|----------------------|
| ~10 active intent clauses per capability | Split the capability — same instinct as a fat controller |
| ~3 evaluations on one clause | Two promises wearing one id (split the clause), or a padded row (drop the evaluations that prove nothing the others don't) |
| One sentence per clause, one line per provenance entry | Rewrite tighter |
| ~150 lines per capability doc | Fat provenance, a capability that should split, or Shape restating the app's own conventions |
| ~50 lines for `compilation.md` | It is describing the app, not constraining it |

## Style

- **Plain sentences a stranger can skim.** A clause or Shape bullet states its
  constraint once, with no hedging, meta-commentary, or rationale paragraphs —
  rationale is a one-line provenance entry. The size limits above bound length;
  this bounds density: prose that pads within the limits is still a finding.
- Prefer **relative links** inside the tree.
- Capability filenames follow the app's resource names (the app's naming conventions)
  so code → doc lookup works by grep — and because the filename is what an
  `intent:` tag names, a rename means retagging its examples. Choose the name
  as if it were permanent.
- **`capabilities/` is flat, and the prefix is the namespace.** Not every
  capability is a resource: the ~10-clause tripwire splits `comments` into
  `comment_threads` and `comment_moderation`, and cross-cutting capabilities
  (authentication, search, notifications, audit logging) never owned a
  resource. Name those **`<domain>_<behaviour>`** — `billing_plan_changes`,
  `billing_invoices`, `billing_dunning` — so `ls capabilities/ | grep billing`
  is a working namespace query. Subdirectories are **not** the way: `intent:`
  tags name a bare filename with no path, so a nested doc cannot be addressed
  by a tag — `agent_primitives evals` reports one as `doc/nested`.
- Keep **Rails app code** out of this tree; it holds decisions and pointers,
  not application source.

## Relationship to the app's workflows

- **`planning-with-primitives`** — seeds or amends the capability doc and its intent clauses while a requirements spec or plan is written, and syncs status and provenance at plan approval.
- **`closing-out-primitives`** — verifies each task with `proofs` and `guard` while a plan runs, then fills `evaluations:`, flips `status:`, and appends provenance at close-out.
- **`reviewing-primitives`** — reviews a plan or a change against the tree, and keeps intent tags intact through a spec refactor.
- **`backfilling-primitives`** — writes the capability doc for an existing feature from its specs and code, after the human confirms each clause in an interview; planning runs it when its gate finds a shipped feature with no doc.

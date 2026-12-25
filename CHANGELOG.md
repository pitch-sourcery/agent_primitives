# Changelog

## [Unreleased]

Two skills replace the ten.

- `primitives` holds the format, the planning steps, tagging, the commands and close-out. `capturing-primitives` interviews you to write the doc for a feature that already exists.
- `import` never deletes, so remove these directories by hand: `primitives-format`, `tagging-intent`, `running-primitives-checks`, `planning-with-primitives`, `closing-out-primitives`, `reviewing-primitives`, `bootstrapping-primitives`, `maintaining-primitives`, `backfilling-primitives`, `integrating-primitives`. Remove any line in your own skills or rules that names one of them.

## [0.2.0] - 2026-12-21

Run `agent_primitives import` again: five skills changed.

- `planning-with-primitives`: a `built` doc goes to `status: amending`, with `plan:` and its index line, in the edit that writes the plan's first new or superseding clause (§ Primitives gate step 4). Final approval now checks that status and no longer sets it. Before, `evals` failed each new clause between drafting and approval.
- `primitives-format`: the planner's write point and § Evaluations follow that change. § Lifecycle, **Superseding**: write the tombstone in the commit that retags or deletes the old clause's examples. Either order across two commits fails `evals`.
- `closing-out-primitives`: § Before starting work has two new checks before the first spec. **Status** checks that the doc is `planned`, or `amending` with this plan. **Provenance** acts on `provenance/unplanned`.
- `backfilling-primitives`: the **From planning** entry points at the new write point.
- `running-primitives-checks`: lists `provenance/unplanned`.
- `evals` reports `provenance/unplanned` when final approval left no `planned` provenance line. On a `planned` doc this is an offence. On an `amending` doc it is a warning, which needs a `planned` line that names the `plan:` path. It is a warning because planning sets `amending` before approval writes the line. This check reads only whether the line is present: `evals` still infers no state from provenance. **A `planned` doc that has no `planned` line now fails `evals`**: append the line (`planning-with-primitives` § At final approval, step 2).
- The `tag/unresolved` message for a tag on a superseded clause now says to retag the example in the commit that writes the tombstone.

## [0.1.0] - 2026-11-15

- `evals` no longer reads provenance. It used to infer mid-amendment state from the newest provenance date, and a same-day `backfilled` line hid the `planned` line after it. A `built` doc mid-amendment now fails `clause/unproven` on its new clauses until you set `status: amending`, `plan:`, and its index line.
- `guard` ranks `amending` with `built`, so `built` → `amending` is not a downgrade. It reports `amending` → `built` as `status/closed-out`.
- Update the status line in your `docs/primitives/index.md` (and `SCHEMA.md`, if it has one) by hand: `import` does not touch the tree.
- New skill `integrating-primitives`: adds hooks for the primitives skills to an app's own planning, implementing and reviewing skills, agents and rules. It surveys first and confirms each file and each edit with you before writing. Run `agent_primitives import` again to get it.

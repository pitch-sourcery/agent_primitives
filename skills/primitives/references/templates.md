# Templates

## A new capability doc

```markdown
---
status: shaping
intent:
  - id: I1
    clause: [One sentence: what is true for the user.]
    evaluations: []
---
# [Capability name]

## Shape

- [Only what the code does not show and compilation.md does not say.]

## Provenance

- YYYY-MM-DD — shaped: docs/brainstorms/YYYY-MM-DD-<name>.md. [What is out of scope.]
```

## A built doc, being changed by a plan

```yaml
status: amending
plan: docs/plans/2026-09-18-deep-comment-threads.md
intent:
  - id: I1
    clause: A reader can reply to any comment.
    evaluations:
      - spec/system/comment_threads_spec.rb
  - id: I4
    clause: Threads never nest deeper than 3 levels.
    superseded_by: [ I5 ]
    superseded_on: 2026-09-18
  - id: I5
    clause: A reader can reply at any depth.
```

I5 has no proof yet. That is a warning while the doc is `amending`, and a failure once it is `built`.

## Provenance lines

```markdown
- 2026-08-05 — planned: docs/plans/2026-08-05-comment-threads.md. Rejected a separate Thread model: nobody opens a thread by itself.
- 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md. Accepted: the depth limit is a validation only.
- 2026-09-19 — amended: I4 superseded by I5, because readers lost replies past the third level.
- 2026-10-02 — backfilled from existing behaviour; intent confirmed by human; prior history in git.
```

## Index line

```markdown
- `comment_threads` — built — readers reply to comments and see them nested. Owns: Comment.
```

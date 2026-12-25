# Changelog

## [Unreleased]

First release as `spec_guard`. It replaces `agent_primitives`, which stopped at 0.2.0, so the versions go on from there.

### New

- `diff --all` covers the whole suite with no tags. It reports examples that were removed, skipped, emptied, or lost assertions or loop cases, and conditions that can now skip them.
- `diff` follows what an example depends on in its own file: `let`, `subject`, hooks, helper methods, matchers, constants, shared groups, and any loop or condition around it. It reports each change once, as `setup/changed` or `setup/weakened`, with the number of examples that depend on it.
- `guard: true` guards an example with no capability doc. It also works on a group, and as `:guard`.
- `guard: "orders#I2"` names a clause, the same as `intent: "orders#I2"`.
- `plan` writes a case that is still to be built, as an empty example, and names its file in the doc. A doc can then say what to build before any code exists.
- Commands write the docs and the tags: `add`, `supersede`, `retire`, `reword`, `remove`, `status`, `history`, `sync` and `tag`.
- `diff --strict` exits 1 when there is a notice. `diff` reports an example that is now skipped.
- `tag --replace CLAUSE` moves an example from one clause to another, such as after two branches gave one id to two clauses.
- Commands that write wait for each other, and write a file whole or not at all.
- `.spec_guard.yml` sets the folders, the tag that commands write, and `require_plan`.

### Changed from agent_primitives

- `evals` is now `check`, and `guard` is now `diff`. `proofs` keeps its name.
- The docs live in `docs/capabilities/`. The history section is `## History`; `## Provenance` is read too.
- Plans are optional. Set `require_plan: true` to require `plan:` on an amending doc and a `planned` history entry.
- Finding codes that began `provenance/` now begin `history/`. A changed or removed proof is reported once for each example, by name, with every clause it proves.
- A command that cannot run exits 2. A failed check still exits 1.
- Spec files are parsed, not matched as text. A tag in a comment, a string or another method's arguments no longer counts, and neither does one built by an expression, such as `intent: names.grep(/x/)`.
- An empty or skipped example no longer proves a clause on a `built` doc. `check` fails, and `status built` refuses.
- `check` warns when the example that proves a clause has no assertion in its file (`proof/no-assertion`), and fails on a spec file that is not valid Ruby (`spec/invalid`).
- `diff` reports new words in a clause even when a new history entry names it. An entry used to silence it.
- `check` also fails when a clause is proven only by an example in a shared group that nothing includes (`proof/unused`).
- `check` fails on a doc with the same key twice in one place (`doc/malformed`), which is what a merge that keeps both sides of a new clause leaves.
- `check` asks for no specs of a `deprecated` capability.
- `diff` accepts a new history entry between older ones, as a merge can leave them. It says so when the doc could not be read at the earlier revision.
- `diff` ignores changes to comments, blank lines, line breaks, indentation and tags. It used to report them as a changed proof.

### Removed

- The `import` command. The skills are now examples in `examples/skills/`, to copy if you want them.
- The check for docs in the retired prose format (`doc/legacy-format`).

### Fixed

- `diff` missed specs in a folder marked `export-ignore` in `.gitattributes`, and specs that a change to the settings had moved out of sight.
- `proofs --since` found nothing when the app was in a subdirectory of its repository.

### Moving from agent_primitives

1. Replace the gem, and rename the commands wherever you run them.
2. To keep your docs where they are, add `.spec_guard.yml`:

   ```yaml
   docs: docs/primitives/capabilities
   tag: intent
   require_plan: true
   ```

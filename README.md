# agent_primitives

Code shows what an app does today. Code does not show what the app must continue to do, or why. Code does not show which spec proves each required behaviour. When coding agents write most of the code, no one keeps this knowledge. Each new agent session starts without it.

The results are concrete. An agent changes a deliberate decision because the decision looks like a bug. An agent proposes an alternative that you rejected before. An agent deletes or weakens the spec for a required behaviour, and the suite stays green.

`agent_primitives` keeps this knowledge in your repository, next to the code. Each capability of the app gets a capability doc. The capability doc states what the capability must do, as numbered intent clauses. Tagged RSpec examples prove each intent clause. Before an agent plans or changes code, it reads the capability doc or an excerpt of it.

The primitives tree is the `docs/primitives/` directory. It contains the capability docs. Each RSpec example that proves an intent clause has an `intent:` tag with the ID of that intent clause. Three commands check the primitives tree:

- `evals` fails CI when an intent clause of a built capability doc has no tagged example. It also fails when a tag names an intent clause that does not exist.
- `guard` reports what a change did to the intent clauses and to the examples that prove them.
- `proofs` lists the tagged examples that prove each intent clause.

Two skills tell your agent when to read, write and check the primitives tree, from planning to review. The `import` command copies these skills into the skills directory of your agent.

What you get:

- A change that removes or weakens a tagged example shows in the `guard` output. If no tagged example remains, `evals` fails.
- `guard` reports each changed intent clause. The skills tell the agent that only your decision can change an intent clause.
- Each capability doc keeps a history of decisions and rejected alternatives. The planning agent reads this history before it proposes an approach. The review agent reports a change that reverses a recorded decision.
- Your planning and implementing workflows write the primitives tree. Your review workflow checks it. You do not write documentation as a separate task.

## The primitives tree

Each capability doc records four things.

| Part | Location | Contents |
| --- | --- | --- |
| **Intent** | `intent:` in the frontmatter | Numbered intent clauses. Each intent clause states one thing that must be true. `I1 — A reader can reply to any comment.` |
| **Shape** | `## Shape` section | Constraints that the implementation must obey, in addition to the framework defaults. |
| **Evaluations** | `evaluations:` on each intent clause | The spec files that prove the intent clause. |
| **Provenance** | `## Provenance` section | A history of decisions, rejected alternatives and accepted debt. Agents add entries and never change them. |

```
docs/primitives/
  SCHEMA.md          # the format contract
  index.md           # one line for each capability doc
  compilation.md     # constraints for the whole app — you own this file
  capabilities/      # one capability doc for each capability
```

Each capability doc keeps its intent clauses and its evaluations in YAML frontmatter. The commands read this frontmatter.

The `intent:` tag is RSpec metadata:

```ruby
it "shows replies nested under their parent", intent: "comment_threads#I2" do
```

An example with an `intent:` tag is a tagged example. An evaluation names the spec file that contains the tagged examples for one intent clause.

Use the same tag to run the tagged examples for one intent clause:

```bash
bundle exec rspec --tag 'intent:comment_threads#I2'
```

## Install

1. Add the gem to your `Gemfile`:

   ```ruby
   gem "agent_primitives", group: :development
   ```

2. Install the gem:

   ```bash
   bundle install
   ```

3. Import the skills. The next section gives the procedure.

## Import the skills

The `import` command copies the two skills into a directory. Use the directory that your editor reads skills from.

```bash
bundle exec agent_primitives import .claude/skills
```

The directory must exist. If the directory does not exist, `import` stops with an error. Without this rule, a mistyped path would create a directory that no editor reads.

`import` adds and updates files. It never deletes a file.

- It adds each skill file of the gem that is not in the directory.
- It updates a skill file of the gem when the version in the gem is different.
- It does not change a file that is identical to the version in the gem.
- It does not change other files in the directory. Your own skills stay as they are.

The command lists each new file and each updated file.

When a new version of the gem removes a file, the CHANGELOG names that file. `import` does not delete it. You must delete it.

To update the skills after a new version of the gem:

1. Run `bundle update agent_primitives`.
2. Run `bundle exec agent_primitives import <dir>` again.
3. Examine the changes with `git diff`.
4. Read the CHANGELOG.
5. Delete each file that the CHANGELOG names as removed.

## Skills

| Skill | Purpose |
| --- | --- |
| `primitives` | The format of the primitives tree, and the steps at planning, building and close-out. Explains the output of `evals`, `guard` and `proofs`. |
| `capturing-primitives` | Writes a capability doc for an existing feature. It asks you about each intent clause before it writes. |

## Check the primitives tree

Three commands check the primitives tree. No command needs a database. No command starts Rails.

### `evals`

`evals` checks the capability docs against the `intent:` tags. An active intent clause is an intent clause that is not superseded or retired. Each active intent clause on a built capability doc must name a spec file. Each spec file that an intent clause names must exist. That file must contain a tagged example for the intent clause.

Each `intent:` tag must be on an example, not on a group. The tag must name an active intent clause. The evaluations of that intent clause must name the file of the tag. A malformed capability doc or tag also fails. Each failure is an offence. `evals` exits 1 when it finds an offence.

```console
$ bundle exec agent_primitives evals
docs/primitives/capabilities/comment_threads.md
  12:1   E  I3 has no evaluation — a built clause must name the spec that proves it   [clause/unproven]

3 capabilities, 14 clauses — 1 offence
```

A capability doc with `status: amending` has shipped, and an approved plan is changing it. The `plan:` key of the doc names that plan. Its intent clauses without evaluations are warnings, not offences. A tag for one of these intent clauses is also a warning. This is also true for the tags of a planned capability doc. The intent clauses that already have evaluations are checked as usual. An amending capability doc without `plan:` is an offence, and so is `plan:` on any other capability doc. When the file that `plan:` names does not exist, `evals` reports a warning.

Final approval of a plan adds a `planned` line to the `## Provenance` section of the capability doc. A planned capability doc without a `planned` line is an offence. An amending capability doc without a `planned` line that names the file in `plan:` gets a warning. It is not an offence, because planning sets `status: amending` before the plan is approved. `evals` reads provenance only to find this line.

### `guard`

`guard` compares the primitives tree with a base revision. It reports each intent clause, evaluation or tagged example that became smaller or different. For example, it reports an intent clause with new words under the same ID. It also reports a tagged example that lost assertions. It does not report growth.

Each `guard` finding is a notice. `guard` exits 0 when the comparison runs. An agent reads its own notices. The agent restores each tagged example or assertion that it removed by accident. An agent sends intent notices to you, because only your decision can change intent.

```console
$ bundle exec agent_primitives guard --base main
spec/system/comment_threads_spec.rb
  7:1   N  the example proving comment_threads#I2 lost 1 assertion(s) — it still carries the tag while proving less of the clause   [proof/weakened]
```

### `proofs`

`proofs` is a lookup, not a check. It lists the tagged examples that prove each intent clause. `proofs` always exits 0.

Compare this list with the examples that the plan names for each intent clause. A planned example that is not in the list has no tag, or does not exist. `proofs --since main` counts the tagged examples for each intent clause that the branch touched. `--format json` also lists the examples that have no tag.

```console
$ bundle exec agent_primitives proofs
comment_threads (built)
  I1  A reader can reply to any comment.          1 tagged example
  I2  Replies show nested under their parent.     1 tagged example
  I3  Threads never nest deeper than 3 levels.    superseded by I4
  I4  A reader can reply at any depth.            1 tagged example

4 clauses, 3 tagged examples
```

### Run `evals` in CI

Add `evals` to your CI workflow. The job fails when `evals` finds an offence.

```yaml
- name: Check intent clauses
  run: bundle exec agent_primitives evals
```

## Use it in your workflows

The skills do not replace your own workflow skills. Add one line to your agent instructions:

```text
When docs/primitives/ exists, load the primitives skill before you plan, build or review a change.
```

Do not write capability docs for all existing features at once. Write one the first time that a plan changes a feature. The `capturing-primitives` skill interviews you for it.

## License

MIT. See `LICENSE`.

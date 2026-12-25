---
name: maintaining-spec-guard
description: >-
  Change the spec_guard gem itself: the commands, the example skills, or the
  packaging. Use when editing anything in this repository.
---

# Maintaining spec_guard

| Change | Home |
|---|---|
| Reading spec files | `lib/spec_guard/rspec_call.rb`, `spec_file.rb`, `example_reader.rb`, `suite.rb`, `example.rb`, `assertion_counter.rb` |
| What an example depends on in its file | `lib/spec_guard/definition_reader.rb`, `surroundings.rb`, `file_index.rb`, `inclusion.rb`, `shared_uses.rb`, `names.rb`, `setup.rb`, `diff/setups.rb` |
| What always runs, and how often | `lib/spec_guard/reach.rb`, `certain.rb`, `lists.rb` |
| Which example became which | `lib/spec_guard/diff/matching.rb` |
| When two pieces of code count as equal | `lib/spec_guard/source.rb` |
| Reading capability docs | `lib/spec_guard/capability.rb` |
| Writing docs and tags | `capability_editor.rb`, `doc_store.rb`, `capability_document.rb`, `status_change.rb`, `agreement.rb`, `evaluations.rb`, `example_tagger.rb`, `example_planner.rb` |
| The project at an earlier commit | `lib/spec_guard/baseline.rb`, `git.rb` |
| What `check`, `diff` and `proofs` report | The file of that name |
| Commands, options and printed text | `lib/spec_guard/cli.rb`, `lib/spec_guard/cli/` |
| The example skills | `examples/skills/` |

- **The simple use comes first.** `guard: true` and `diff` must keep working in an app with no config and no docs.
- **The gem never runs or loads the app.** Spec files are parsed with Prism.
- **What is not known counts.** A statement around a guarded example that the gem does not recognise is taken to affect it. Add to the list of harmless ones, not to a list of what to follow.
- **`check` fails only on what is certain.** An example that may be skipped, or a list whose size is not known, passes `check`. `diff` is where a doubt is reported.
- **Ask RSpec, not the documentation.** Before you add a case, run it with RSpec to see what the example does. `spec/spec_guard/diff/examples_loss_spec.rb` holds the ways found so far to make a failing example go away.
- **Finding codes are public.** Messages can be reworded; renaming a code such as `proof/removed` is a breaking change.
- **Every write to a doc goes through `CapabilityEditor`,** and is saved by `DocStore`, which first reads it back.
- **The example skills stand alone.** They name no app, and no tool except this gem.

Run `bundle exec rake` before you commit, and add a line under `## [Unreleased]` in `CHANGELOG.md` for anything a user would notice.

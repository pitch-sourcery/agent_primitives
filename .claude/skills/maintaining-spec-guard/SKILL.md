---
name: maintaining-spec-guard
description: >-
  Change the spec_guard gem itself: the commands, the example skills, or the
  packaging. Use when editing anything in this repository.
---

# Maintaining spec_guard

| Change | Home |
|---|---|
| Reading spec files | `lib/spec_guard/rspec_call.rb`, `spec_file.rb`, `suite.rb`, `example.rb`, `assertion_counter.rb` |
| What an example uses in its file | `lib/spec_guard/definition.rb`, `setup.rb`, `diff/setups.rb` |
| When two pieces of code count as equal | `lib/spec_guard/source.rb` |
| Reading capability docs | `lib/spec_guard/capability.rb` |
| Writing docs and tags | `capability_editor.rb`, `doc_store.rb`, `capability_document.rb`, `evaluations.rb`, `example_tagger.rb`, `example_planner.rb` |
| What `check`, `diff` and `proofs` report | The file of that name |
| Commands, options and printed text | `lib/spec_guard/cli.rb`, `lib/spec_guard/cli/` |
| The example skills | `examples/skills/` |

- **The simple use comes first.** `guard: true` and `diff` must keep working in an app with no config and no docs.
- **The gem never runs or loads the app.** Spec files are parsed with Prism.
- **Finding codes are public.** Messages can be reworded; renaming a code such as `proof/removed` is a breaking change.
- **Every write to a doc goes through `CapabilityEditor`,** and is saved by `DocStore`, which first reads it back.
- **The example skills stand alone.** They name no app, and no tool except this gem.

Run `bundle exec rake` before you commit, and add a line under `## [Unreleased]` in `CHANGELOG.md` for anything a user would notice.

---
name: capturing-capabilities
description: >-
  Write the capability doc for a feature that already exists, by interviewing
  the user about which of its behaviour is intended. Use when the user asks to
  capture or backfill a feature, or when a live feature that is about to change
  has no capability doc.
---

# Capturing an existing feature

Specs and code show what a feature does. Only the user knows which of it is intended, why, and where it stops. The interview is most of the work, so do it in the conversation, never in a subagent. The `capabilities` skill says how to write a clause.

Capture one capability at a time, when work is about to touch it.

## 1. Gather candidates

Read the feature's specs, then its code. List each behaviour with its evidence: a spec and its line, or a file and line where no spec covers it. Do not join behaviours to keep the list short: more than about ten means the capability should split. Write nothing yet.

## 2. Interview

Ask a few questions at a time, one subject at a time. Show the behaviour and its evidence, and offer answers. One answer is always "accidental: it just happens to do this".

For each candidate, stop at the first no:

1. **Is it intended?** If it is accidental, would anyone notice a change? If nobody would, drop it.
2. **Why?** Who notices when it breaks? With no reason, it is an open question, not a clause.
3. **Where is the edge?** Who is left out? What happens at zero, at the limit, without permission, on failure? A behaviour found here is a new candidate.
4. **Would you block a pull request that broke this?** Read the clause back as you will write it.

Then ask about each of these by name. "Anything else?" gets nothing.

- **What no spec covers:** empty states, limits, failures that people rely on.
- **Quirks:** bugs that people now depend on, and behaviour already due to change.
- **Boundaries:** what belongs to a neighbouring capability, and who approves changes.
- **Promises made outside:** contracts, compliance, accessibility, anything sold.

If the code and an answer disagree, show the evidence and ask which is right. If the user does not know, record the question and who might know.

**Read the whole list back** in one message: each clause, its reason, its edge, and the spec that proves it or the gap. Write only after they confirm it.

## 3. Write the doc

1. Run `spec_guard add <capability> "<clause>" --why "<reason>"` for each clause.
2. Run `spec_guard tag <file>:<line> '<capability>#I<n>'` for each spec that already proves one. Do not tag an example that would survive the clause being broken: narrow the clause to what is proven, or report the gap.
3. Run `spec_guard history <capability> "backfilled from existing behaviour; intent confirmed by the user"`.
4. Run `spec_guard sync`, then `spec_guard check`. It stays red for a clause with no proof until someone writes the spec.

## 4. Report

Give the path, then: clauses with no proof, open questions, behaviour that is not promised, and places where the code is wrong.

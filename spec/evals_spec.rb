# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "agent_primitives/evals"

# Builds primitives trees in the per-example tmpdir spec_helper provides.
module EvalsHelpers
  def capability(name, body)
    write "docs/primitives/capabilities/#{name}.md", body
  end

  def spec_file(relative, body)
    write relative, body
  end

  def write(relative, body)
    path = File.join(project, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
    path
  end

  def evals
    AgentPrimitives::Evals.run(root: project)
  end

  def codes
    evals.findings.map(&:code)
  end

  # A doc where every active clause is proven, used as the baseline the negative
  # cases each break in one way.
  def proven_tree
    capability "comment_threads", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      ---
      # Comment threads

      ## Provenance

      - 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.
    DOC

    spec_file "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads", type: :system do
        it "lets a reader reply", intent: "comment_threads#I1" do
        end
      end
    SPEC
  end
end

RSpec.configure { |config| config.include EvalsHelpers }

RSpec.describe AgentPrimitives::Evals do
  it "passes when every active clause is proven by a tagged example" do
    proven_tree

    result = evals

    expect(result).to be_ok
    expect(result.findings).to be_empty
    expect(result.capabilities).to eq(1)
    expect(result.clauses).to eq(1)
  end

  it "fails a built clause that names no evaluation" do
    capability "comment_threads", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: A reader can reply to any comment.
      ---
      # Comment threads

      ## Provenance

      - 2026-08-07 — built: a plan.
    DOC

    expect(codes).to eq([ "clause/unproven" ])
    expect(evals.findings.first.line).to eq(4), "the offence should point at the clause, not the file"
  end

  # `unproven: true` used to buy a clause a warning instead of a failure. It
  # was the one way a built capability could stay green with nothing proving
  # it, which made it the one thing a backfill reached for. The key is gone:
  # a built clause names a spec or the run is red.
  it "fails a built clause with no evaluation, however it is annotated" do
    capability "comment_threads", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: A reader can reply at any depth.
          unproven: true
      ---
      # Comment threads

      ## Provenance

      - 2026-10-02 — backfilled from existing behaviour; prior history in git.
    DOC

    expect(codes).to eq([ "clause/unproven" ])
  end

  # Mid-amendment state used to be inferred from the newest provenance date,
  # and a same-day backfill shadowed the plan after it. Status is now set,
  # not inferred: provenance never changes what evals reports.
  it "fails a built doc's rowless clause whatever its provenance says" do
    capability "comment_threads", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: A reader can reply at any depth.
      ---
      # Comment threads

      ## Provenance

      - 2026-11-06 — backfilled from existing behaviour; prior history in git.
      - 2026-11-06 — planned: docs/plans/2026-11-06-threads.md.
    DOC

    expect(codes).to eq([ "clause/unproven" ])
  end

  # Close-out removes the key in the same edit that flips the status, so one
  # left behind is a close-out half done.
  it "fails a plan: key on a doc that is not amending" do
    proven_tree
    doc = File.join(project, "docs/primitives/capabilities/comment_threads.md")
    File.write(doc, File.read(doc).sub("status: built\n", "status: built\nplan: docs/plans/2026-09-18-threads.md\n"))

    expect(evals).not_to be_ok
    expect(codes).to eq([ "status/plan-stale" ])
  end

  it "fails an evaluation whose spec file does not exist" do
    proven_tree
    FileUtils.rm(File.join(project, "spec/system/comment_threads_spec.rb"))

    expect(codes).to include("evaluation/missing-file")
  end

  it "fails an evaluation whose spec file carries no matching tag" do
    proven_tree
    spec_file "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads", type: :system do
        it "lets a reader reply" do
        end
      end
    SPEC

    expect(codes).to eq([ "evaluation/untagged" ])
  end

  it "fails a tag naming a capability that does not exist" do
    proven_tree
    spec_file "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        it "bills", intent: "billing#I1" do
        end
      end
    SPEC

    expect(codes).to eq([ "tag/unresolved" ])
  end

  it "fails a tag naming a superseded clause" do
    capability "comment_threads", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: Threads never nest deeper than 3 levels.
          superseded_by: [ I2 ]
          superseded_on: 2026-09-18
        - id: I2
          clause: A reader can reply at any depth.
          evaluations:
            - spec/system/comment_threads_spec.rb
      ---
      # Comment threads

      ## Provenance

      - 2026-09-19 — amended: I1 superseded by I2.
    DOC

    spec_file "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads" do
        it "caps depth", intent: "comment_threads#I1" do
        end

        it "replies at any depth", intent: "comment_threads#I2" do
        end
      end
    SPEC

    expect(codes).to eq([ "tag/unresolved" ])
  end

  it "fails a tagged spec file the clause does not list" do
    proven_tree
    spec_file "spec/requests/comments_spec.rb", <<~SPEC
      RSpec.describe "Comments" do
        it "replies", intent: "comment_threads#I1" do
        end
      end
    SPEC

    expect(codes).to eq([ "tag/undeclared" ])
  end

  it "fails a malformed tag value" do
    proven_tree
    spec_file "spec/requests/comments_spec.rb", <<~SPEC
      RSpec.describe "Comments" do
        it "replies", intent: "comment_threads" do
        end
      end
    SPEC

    expect(codes).to eq([ "tag/malformed" ])
  end

  it "reads a %w list of tags on one example" do
    capability "billing", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: An owner can change plan mid-cycle.
          evaluations:
            - spec/system/billing_spec.rb
        - id: I2
          clause: A proration line appears on the next invoice.
          evaluations:
            - spec/system/billing_spec.rb
      ---
      # Billing

      ## Provenance

      - 2026-08-07 — built: a plan.
    DOC

    spec_file "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        it "changes the plan and prorates", intent: %w[billing#I1 billing#I2] do
        end
      end
    SPEC

    expect(evals).to be_ok
  end

  # The tag still resolves — it names a live clause and the doc lists the file —
  # so the only thing wrong with it is where it sits, and that is the one thing
  # reported. Reporting it again as an untagged evaluation would describe one
  # mistake twice.
  it "fails a tag sitting on the group rather than the example" do
    capability "billing", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: An owner can change plan mid-cycle.
          evaluations:
            - spec/system/billing_spec.rb
      ---
      # Billing

      ## Provenance

      - 2026-08-07 — built: a plan.
    DOC

    spec_file "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        describe "plan changes", intent: "billing#I1" do
          it "changes the plan" do
          end
        end
      end
    SPEC

    expect(codes).to eq([ "tag/misplaced" ])
  end

  it "accepts a tag whose metadata wraps onto its own line" do
    capability "billing", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: An owner can change plan mid-cycle.
          evaluations:
            - spec/system/billing_spec.rb
      ---
      # Billing

      ## Provenance

      - 2026-08-07 — built: a plan.
    DOC

    spec_file "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        it "changes the plan mid-cycle and prorates the difference",
           intent: "billing#I1" do
        end
      end
    SPEC

    expect(evals).to be_ok
  end

  describe "docs not yet built" do
    it "exempts a planned doc from coverage" do
      capability "onboarding", <<~DOC
        ---
        status: planned
        intent:
          - id: I1
            clause: A new account lands on a setup checklist.
        ---
        # Onboarding

        ## Provenance

        - 2026-08-17 — planned: a plan.
      DOC

      expect(evals).to be_ok
    end

    it "warns on a tag whose planned clause has no row yet" do
      capability "onboarding", <<~DOC
        ---
        status: planned
        intent:
          - id: I1
            clause: A new account lands on a setup checklist.
        ---
        # Onboarding

        ## Provenance

        - 2026-08-17 — planned: a plan.
      DOC
      spec_file "spec/system/onboarding_spec.rb", <<~SPEC
        RSpec.describe "Onboarding", type: :system do
          it "lands on the checklist", intent: "onboarding#I1" do
          end
        end
      SPEC

      expect(evals).to be_ok
      expect(codes).to eq([ "tag/in-flight" ])
    end
  end

  # Final approval writes the status and the `planned` line in one step, and
  # the line was the half that got skipped when the build started straight
  # after. Presence only: provenance still changes no other finding.
  describe "the planned provenance line" do
    def planned(provenance)
      capability "onboarding", <<~DOC
        ---
        status: planned
        intent:
          - id: I1
            clause: A new member lands on the checklist.
        ---
        # Onboarding

        ## Provenance

        #{provenance}
      DOC
    end

    it "fails a planned doc whose provenance has no planned line" do
      planned "- 2026-08-10 — shaped: a brainstorm."

      expect(evals).not_to be_ok
      expect(codes).to eq([ "provenance/unplanned" ])
      expect(evals.findings.first.line).to eq(9), "the offence should point at the provenance heading"
    end

    it "fails a planned doc with no provenance section" do
      capability "onboarding", <<~DOC
        ---
        status: planned
        intent:
          - id: I1
            clause: A new member lands on the checklist.
        ---
        # Onboarding
      DOC

      expect(codes).to eq([ "provenance/unplanned" ])
    end

    it "does not count the word planned outside the event slot" do
      planned "- 2026-08-10 — shaped: checklist planned for later."

      expect(codes).to eq([ "provenance/unplanned" ])
    end
  end

  describe "a doc an approved plan is amending" do
    before { write "docs/plans/2026-09-18-threads.md", "# Plan\n" }

    def amending(intent, plan: "plan: docs/plans/2026-09-18-threads.md")
      capability "comment_threads", <<~DOC
        ---
        status: amending
        #{plan}
        intent:
        #{intent.chomp.gsub(/^/, '  ')}
        ---
        # Comment threads

        ## Provenance

        - 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.
        - 2026-09-18 — planned: docs/plans/2026-09-18-threads.md.
      DOC
    end

    let(:proven_and_new) do
      <<~YAML
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
        - id: I2
          clause: Replies nest under their parent.
      YAML
    end

    it "warns on a new clause with no row, without failing" do
      amending <<~YAML
        - id: I1
          clause: A reader can reply at any depth.
      YAML

      expect(evals).to be_ok
      expect(codes).to eq([ "clause/in-flight" ])
    end

    # The status must not become a blanket pass: ten proven clauses and one
    # new one would otherwise lose their protection for the whole plan.
    it "still fails a row the doc already had, once that row breaks" do
      amending proven_and_new

      expect(evals).not_to be_ok
      expect(codes).to contain_exactly("evaluation/missing-file", "clause/in-flight")
    end

    it "warns on a tag for a clause with no row yet, and fails one for a clause that has rows" do
      amending proven_and_new
      spec_file "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
          end
        end
      SPEC
      spec_file "spec/requests/comments_spec.rb", <<~SPEC
        RSpec.describe "Comments", type: :request do
          it "nests a reply", intent: "comment_threads#I2" do
          end

          it "accepts a reply", intent: "comment_threads#I1" do
          end
        end
      SPEC

      expect(evals.findings.map { |f| [ f.code, f.path ] }).to contain_exactly(
        [ "clause/in-flight", "docs/primitives/capabilities/comment_threads.md" ],
        [ "tag/in-flight", "spec/requests/comments_spec.rb" ],
        [ "tag/undeclared", "spec/requests/comments_spec.rb" ]
      )
    end

    it "warns when the plan it names is no longer on disk" do
      amending <<~YAML
        - id: I1
          clause: A reader can reply at any depth.
      YAML
      FileUtils.rm(File.join(project, "docs/plans/2026-09-18-threads.md"))

      expect(evals).to be_ok
      expect(codes).to contain_exactly("status/plan-missing", "clause/in-flight")
    end

    it "warns when the plan it names is a directory rather than a plan" do
      amending <<~YAML, plan: "plan: docs/plans/"
        - id: I1
          clause: A reader can reply at any depth.
      YAML

      expect(evals).to be_ok
      expect(codes).to contain_exactly("status/plan-missing", "clause/in-flight")
    end

    # Planning sets `amending` with the first new clause, before approval can
    # write the line, so a missing one must not fail a planning session.
    it "warns when no planned line names its plan, without failing" do
      capability "comment_threads", <<~DOC
        ---
        status: amending
        plan: docs/plans/2026-09-18-threads.md
        intent:
          - id: I1
            clause: A reader can reply at any depth.
        ---
        # Comment threads

        ## Provenance

        - 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.
        - 2026-08-01 — planned: docs/plans/2026-08-01-comment-threads.md.
      DOC

      expect(evals).to be_ok
      expect(codes).to contain_exactly("provenance/unplanned", "clause/in-flight")
      expect(evals.findings.find { |f| f.code == "provenance/unplanned" }.severity).to eq(:warning)
    end

    it "fails when it does not name the plan changing it" do
      amending <<~YAML, plan: ""
        - id: I1
          clause: A reader can reply at any depth.
      YAML

      expect(evals).not_to be_ok
      expect(codes).to contain_exactly("status/plan-unnamed", "clause/in-flight")
    end
  end

  describe "document structure" do
    it "fails a doc still using the retired prose sections" do
      capability "old", <<~DOC
        ---
        status: built
        ---
        # Old

        ## Intent

        - **I1** — A thing must be true.

        ## Evaluations

        | Clause | Proven at |
        |--------|-----------|
        | I1 | spec/system/old_spec.rb |
      DOC

      expect(codes).to eq([ "doc/legacy-format" ])
    end

    it "fails a doc carrying the retired specs: frontmatter key" do
      capability "old", <<~DOC
        ---
        status: built
        specs:
          - spec/system/old_spec.rb
        intent:
          - id: I1
            clause: A thing must be true.
        ---
        # Old
      DOC

      expect(codes).to eq([ "doc/legacy-format" ])
    end

    it "fails duplicated clause ids" do
      capability "comment_threads", <<~DOC
        ---
        status: shaping
        intent:
          - id: I1
            clause: A reader can reply.
          - id: I1
            clause: A reader can edit.
        ---
        # Comment threads
      DOC

      expect(codes).to eq([ "clause/duplicate-id" ])
    end

    it "fails a supersession pointing at a clause the doc does not define" do
      capability "comment_threads", <<~DOC
        ---
        status: shaping
        intent:
          - id: I1
            clause: A reader can reply.
            superseded_by: [ I9 ]
        ---
        # Comment threads
      DOC

      expect(codes).to eq([ "clause/dangling-supersession" ])
    end

    it "fails an unparseable frontmatter block" do
      capability "broken", <<~DOC
        ---
        status: built
        intent:
          - id: I1
           clause: badly indented
        ---
        # Broken
      DOC

      expect(codes).to eq([ "doc/malformed" ])
    end

    # The failure this replaces was silent: `Capability.load_all` globs one level
    # deep, so a nested doc's clauses did not exist as far as the tool was
    # concerned and the run stayed green over the gap.
    it "fails a capability doc nested in a subdirectory" do
      proven_tree
      capability "billing/plans", <<~DOC
        ---
        status: built
        intent:
          - id: I1
            clause: An owner can change plan mid-cycle.
        ---
        # Plans
      DOC

      expect(codes).to eq([ "doc/nested" ])
    end

    it "fails a doc with no frontmatter at all" do
      capability "bare", "# Bare\n\nJust prose.\n"

      expect(codes).to eq([ "doc/malformed" ])
    end

    it "keeps checking the rest of the tree when one doc is broken" do
      proven_tree
      capability "bare", "# Bare\n"

      expect(codes).to eq([ "doc/malformed" ])
    end
  end

  it "raises when there is no primitives tree to check" do
    expect { evals }.to raise_error(AgentPrimitives::Error, %r{docs/primitives/capabilities})
  end
end

RSpec.describe AgentPrimitives::CLI, "evals" do
  def run(*argv)
    out = StringIO.new
    err = StringIO.new
    code = described_class.new([ "evals", "--path", project, *argv ], out: out, err: err).run
    [ code, out.string, err.string ]
  end

  it "exits 0 and summarises a clean tree" do
    proven_tree

    code, out, = run

    expect(code).to eq(0)
    expect(out).to include("1 capability, 1 clause — no offences")
  end

  it "exits 1 and prints one line per offence" do
    proven_tree
    FileUtils.rm(File.join(project, "spec/system/comment_threads_spec.rb"))

    code, out, = run

    expect(code).to eq(1)
    expect(out).to include("docs/primitives/capabilities/comment_threads.md")
      .and include("4:1   E  ").and include("[evaluation/missing-file]")
  end

  it "reports an amending doc's warning in the summary without failing" do
    write "docs/plans/2026-09-18-threads.md", "# Plan\n"
    capability "comment_threads", <<~DOC
      ---
      status: amending
      plan: docs/plans/2026-09-18-threads.md
      intent:
        - id: I1
          clause: A reader can reply at any depth.
      ---
      # Comment threads

      ## Provenance

      - 2026-08-07 — built: the first plan.
      - 2026-09-18 — planned: docs/plans/2026-09-18-threads.md.
    DOC

    code, out, = run

    expect(code).to eq(0)
    expect(out).to include("1 warning")
  end

  it "emits machine-readable findings with --format json" do
    proven_tree
    FileUtils.rm(File.join(project, "spec/system/comment_threads_spec.rb"))

    code, out, = run("--format", "json")
    payload = JSON.parse(out)

    expect(code).to eq(1)
    expect(payload["errors"]).to eq(1)
    expect(payload["findings"].first).to include("code" => "evaluation/missing-file")
  end

  it "reports a missing tree as an error rather than crashing" do
    code, _, err = run

    expect(code).to eq(1)
    expect(err).to start_with("error: no capability docs")
  end

  it "rejects an unknown format instead of silently falling back to text" do
    code, _, err = run("--format", "jsonn")

    expect(code).to eq(1)
    expect(err).to include("format must be text or json")
  end
end

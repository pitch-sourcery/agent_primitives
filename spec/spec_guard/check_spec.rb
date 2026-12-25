# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::Check do
  def check = described_class.new(project).call

  def codes = check.findings.map(&:code)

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

      ## History

      - 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.
    DOC

    write "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads", type: :system do
        it "lets a reader reply", intent: "comment_threads#I1" do
          expect(page).to have_text("Reply")
        end
      end
    SPEC
  end

  it "passes when every active clause is proven by a tagged example" do
    proven_tree

    result = check

    expect(result).to be_ok
    expect(result.findings).to be_empty
    expect(result.capabilities).to eq(1)
    expect(result.clauses).to eq(1)
  end

  {
    "has no body" => ['it "a", guard: "comment_threads#I1"', "proof/unwritten"],
    "has an empty body" => ['it("a", guard: "comment_threads#I1") { }', "proof/unwritten"],
    "is skipped" => ['it("a", guard: "comment_threads#I1") { skip; expect(1).to eq(1) }', "proof/skipped"],
    "is skipped by its metadata" => ['it("a", skip: "slow", guard: "comment_threads#I1") { expect(1).to eq(1) }',
                                     "proof/skipped"],
    "is skipped inside another block" =>
      ['it("a", guard: "comment_threads#I1") { aggregate_failures { skip; expect(1).to eq(1) } }', "proof/skipped"],
    "is skipped before an `ensure`" =>
      ["it \"a\", guard: \"comment_threads#I1\" do\nskip\nexpect(1).to eq(1)\nensure\nx\nend", "proof/skipped"],
    "is in a loop over nothing" =>
      ['[].each { it("a", guard: "comment_threads#I1") { expect(1).to eq(1) } }', "proof/skipped"],
    "is in a shared group that nothing includes" =>
      ['shared_examples("b") { it("a", guard: "comment_threads#I1") { expect(1).to eq(1) } }', "proof/unused"],
    "is in a shared group that only a comment includes" =>
      ["# include_examples 'b'\nshared_examples('b') { it('a', guard: 'comment_threads#I1') { expect(1).to eq(1) } }",
       "proof/unused"],
    "is in a shared group that only a skipped group includes" =>
      ["shared_examples('b') { it('a', guard: 'comment_threads#I1') { expect(1).to eq(1) } }\n" \
       "xcontext('c') { include_examples 'b' }", "proof/unused"],
    "is in a shared group that only an unused one includes" =>
      ["shared_examples('b') { it('a', guard: 'comment_threads#I1') { expect(1).to eq(1) } }\n" \
       "shared_examples('c') { include_examples 'b' }", "proof/unused"],
    "uses a helper that skips" =>
      ['def later = skip("no"); it("a", guard: "comment_threads#I1") { later; expect(1).to eq(1) }', "proof/skipped"],
    "uses a `let` that skips" =>
      ['let(:user) { skip "later" }; it("a", guard: "comment_threads#I1") { expect(user).to be }', "proof/skipped"]
  }.each do |state, (example, code)|
    it "fails a built clause whose example #{state}" do
      proven_tree
      write "spec/system/comment_threads_spec.rb", "RSpec.describe(1) do\n  #{example}\nend\n"

      expect(codes).to eq([code])
    end
  end

  {
    "next to one that skips" => '%s; it("b") { skip "later" }',
    "next to a planned one" => 'pending "to do"; %s; it "to do as well"',
    "next to a `let` that skips and that it does not use" => "let(:user) { skip }; %s",
    "in a loop with one that skips" => "[1].each_with_index { %s; context(1) { it(2) { skip } } }",
    "under a `skip` hook for other examples" => "before(:each, :slow) { skip }; %s",
    "that uses a `let` with the name `pending`" => "let(:pending) { 1 }; before { pending }; %s",
    "in the `else` of `if false`" => "if false then 1 else %s end",
    "under a hook that skips on a condition" => 'before { skip if ENV["CI"] }; %s',
    "in a shared group with a name made in a loop" =>
      "shared_examples('s 1') { %s }; [1].each { |n| include_examples \"s \#{n}\" }",
    "under an `around` that finds it another way" =>
      "around { |example| binding.local_variable_get(:example).run }; %s",
    "in a loop that looks at its condition last" => "begin; %s; end while false",
    "defined by a module on the group that extends it" =>
      "Adds = Module.new { def self.extended(base) = base.%s }; extend Adds",
    "in an inner group that takes back a skip" => "xdescribe(1) { describe(2, skip: false) { %s } }",
    "in a group that takes back its own skip" => "xdescribe(1, skip: false) { %s }",
    "under an `around` that runs it through a gem" => "around { |example| example.run_with_retry retry: 3 }; %s",
    "in a loop over a list that is built in steps" => "rows = [1]; rows = rows.map(&:to_s); rows.each { %s }",
    "in a loop over a list that is emptied on a condition" => 'rows = [1]; rows = [] if ENV["X"]; rows.each { %s }',
    "in a loop over a list with the name of an empty one elsewhere" =>
      "describe(2) { it(3) { rows = []; rows } }; rows = Row.all; rows.each { %s }",
    "in a loop over an empty list that is handed to a method" => "rows = []; fill(rows); rows.each { %s }",
    "that uses a value called `pending`" => "include Orders; before { expect([pending, skip.to_a]) }; %s",
    "whose `let!` that skips is replaced" =>
      'let!(:rows) { skip "say which" }; describe(2) { let!(:rows) { [1] }; %s }',
    "in a shared group whose `let` that skips is for who runs it to replace" =>
      'shared_examples("s") { let(:row) { skip "say which" }; before { row }; %s }; ' \
      'it_behaves_like("s") { let(:row) { 1 } }',
    "in a method whose name is put together" => "def self.adds_one = %s; send(\"adds_\#{:one}\")",
    "in a shared group that is sent" => 'shared_examples("s") { %s }; send(:include_examples, "s")',
    "whose helper skips only when it has no value yet" =>
      'def link = @link ||= skip("no server"); before { @link = 1; link }; %s',
    "whose `let` that skips is replaced after `include_context`" =>
      'shared_context("s") { let(:row) { skip "say which" } }; include_context "s"; let(:row) { 1 }; before { row }; ' \
      "%s",
    "with a class whose `skip` is its own" =>
      'require "strscan"; class Reader < StringScanner; def past = skip(/ /); end; before { Reader.new(" ").past }; %s',
    "with a hook that uses an empty constant" => "NONE = [].freeze; before { @all = NONE }; %s",
    "in a loop over a list that is filled later" => "rows = []; rows << 1; rows.each { %s }",
    "whose helper skips when it is called on a condition" =>
      'def later = skip("no"); before { later if ENV["X"] }; %s',
    "whose helper returns before it skips" =>
      'def ready = (return if ENV["X"]; skip("no")); before { ready }; %s',
    "with a skip in a block that may not be called" => "before { on_mac { skip } }; %s",
    "under an `around` that hands its example on" => "around { |example| travel(&example) }; %s",
    "in a method called by its name" => "def self.adds = %s; send(:adds)",
    "in a group with the name of the shared group it includes" =>
      'shared_examples("s") { %s }; describe("s") { include_examples "s" }',
    "in a shared group that another one includes" =>
      'shared_examples("s") { %s }; shared_examples("t") { include_examples "s" }; include_examples "t"',
    "in a shared group that a project's own method includes" => 'shared_examples("s") { %s }; it_acts_like "s"'
  }.each do |place, body|
    it "accepts an example #{place}" do
      proven_tree
      write "spec/system/comment_threads_spec.rb",
            "RSpec.describe(1) { #{body.sub('%s', 'it("a", guard: "comment_threads#I1") { expect(1).to eq(1) }')} }"

      expect(codes).to be_empty
    end
  end

  # RSpec takes the innermost value of each option.
  {
    "skip: true" => "skip: false", "pending: true" => "pending: false", "if: false" => "if: true",
    "unless: true" => "unless: false"
  }.each do |outer, inner|
    it "accepts an example with `#{inner}` in a group with `#{outer}`" do
      proven_tree
      write "spec/system/comment_threads_spec.rb",
            "RSpec.describe(1, #{outer}) { it('a', #{inner}, guard: 'comment_threads#I1') { expect(1).to eq(1) } }"

      expect(codes).to be_empty
    end
  end

  {
    "`xit` with `skip: false`" =>
      "describe(1) { xit('a', skip: false, guard: 'comment_threads#I1') { expect(1).to eq 1 } }",
    "another option than the one of its group" =>
      "describe(1, skip: true) { it('a', pending: false, guard: 'comment_threads#I1') { expect(1).to eq 1 } }",
    "a `skip` in its code" =>
      "describe(1, skip: true) { it('a', skip: false, guard: 'comment_threads#I1') { skip; expect(1).to eq 1 } }"
  }.each do |what, code|
    it "fails an example that is still skipped, with #{what}" do
      proven_tree
      write "spec/system/comment_threads_spec.rb", code

      expect(codes).to eq(["proof/skipped"])
    end
  end

  it "accepts an example in a shared group that a support file includes" do
    proven_tree
    write "spec/system/comment_threads_spec.rb",
          'shared_examples("b") { it("a", guard: "comment_threads#I1") { expect(1).to eq(1) } }'
    write "spec/support/all.rb", 'RSpec.describe(1) { include_examples "b" }'

    expect(codes).to be_empty
  end

  it "warns when the example has no assertion in its file" do
    proven_tree
    write "spec/system/comment_threads_spec.rb", 'it("a", guard: "comment_threads#I1") { replies_shown }'

    expect(check).to be_ok
    expect(codes).to eq(["proof/no-assertion"])
  end

  it "fails on a spec file that is not valid Ruby" do
    proven_tree
    write "spec/system/comment_threads_spec.rb",
          "it(\"a\", guard: \"comment_threads#I1\") { expect(1).to eq(1) }\nend\n"

    expect(codes).to eq(["spec/invalid"])
  end

  it "accepts an example that an expression may skip" do
    proven_tree
    write "spec/system/comment_threads_spec.rb",
          'it("a", skip: ENV["CI"], guard: "comment_threads#I1") { expect(1).to eq(1) }'

    expect(codes).to be_empty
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

      ## History

      - 2026-08-07 — built: a plan.
    DOC

    expect(codes).to eq(["clause/unproven"])
    expect(check.findings.first.line).to eq(4), "the offence should point at the clause, not the file"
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

      ## History

      - 2026-10-02 — backfilled from existing behaviour; prior history in git.
    DOC

    expect(codes).to eq(["clause/unproven"])
  end

  # Mid-amendment state used to be inferred from the newest provenance date,
  # and a same-day backfill shadowed the plan after it. Status is now set,
  # not inferred: provenance never changes what evals reports.
  it "fails a built doc's rowless clause whatever its history says" do
    capability "comment_threads", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: A reader can reply at any depth.
      ---
      # Comment threads

      ## History

      - 2026-11-06 — backfilled from existing behaviour; prior history in git.
      - 2026-11-06 — planned: docs/plans/2026-11-06-threads.md.
    DOC

    expect(codes).to eq(["clause/unproven"])
  end

  # Close-out removes the key in the same edit that flips the status, so one
  # left behind is a close-out half done.
  it "fails a plan: key on a doc that is not amending" do
    proven_tree
    doc = File.join(app, "docs/capabilities/comment_threads.md")
    File.write(doc, File.read(doc).sub("status: built\n", "status: built\nplan: docs/plans/2026-09-18-threads.md\n"))

    expect(check).not_to be_ok
    expect(codes).to eq(["status/plan-stale"])
  end

  it "fails an evaluation whose spec file does not exist" do
    proven_tree
    FileUtils.rm(File.join(app, "spec/system/comment_threads_spec.rb"))

    expect(codes).to include("evaluation/missing-file")
  end

  it "fails an evaluation whose spec file carries no matching tag" do
    proven_tree
    write "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads", type: :system do
        it "lets a reader reply" do
        end
      end
    SPEC

    expect(codes).to eq(["evaluation/untagged"])
  end

  it "fails a tag naming a capability that does not exist" do
    proven_tree
    write "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        it "bills", intent: "billing#I1" do
          expect(page).to have_text("Reply")
        end
      end
    SPEC

    expect(codes).to eq(["tag/unresolved"])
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

      ## History

      - 2026-09-19 — amended: I1 superseded by I2.
    DOC

    write "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads" do
        it "caps depth", intent: "comment_threads#I1" do
          expect(page).to have_text("Reply")
        end

        it "replies at any depth", intent: "comment_threads#I2" do
          expect(page).to have_text("Reply")
        end
      end
    SPEC

    expect(codes).to eq(["tag/unresolved"])
  end

  it "fails a tagged spec file the clause does not list" do
    proven_tree
    write "spec/requests/comments_spec.rb", <<~SPEC
      RSpec.describe "Comments" do
        it "replies", intent: "comment_threads#I1" do
          expect(page).to have_text("Reply")
        end
      end
    SPEC

    expect(codes).to eq(["tag/undeclared"])
  end

  it "fails a malformed tag value" do
    proven_tree
    write "spec/requests/comments_spec.rb", <<~SPEC
      RSpec.describe "Comments" do
        it "replies", intent: "comment_threads" do
          expect(page).to have_text("Reply")
        end
      end
    SPEC

    expect(codes).to eq(["tag/malformed"])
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

      ## History

      - 2026-08-07 — built: a plan.
    DOC

    write "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        it "changes the plan and prorates", intent: %w[billing#I1 billing#I2] do
          expect(page).to have_text("Reply")
        end
      end
    SPEC

    expect(check).to be_ok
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

      ## History

      - 2026-08-07 — built: a plan.
    DOC

    write "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        describe "plan changes", intent: "billing#I1" do
          it "changes the plan" do
          end
        end
      end
    SPEC

    expect(codes).to eq(["tag/misplaced"])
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

      ## History

      - 2026-08-07 — built: a plan.
    DOC

    write "spec/system/billing_spec.rb", <<~SPEC
      RSpec.describe "Billing" do
        it "changes the plan mid-cycle and prorates the difference",
           intent: "billing#I1" do
          expect(page).to have_text("Reply")
        end
      end
    SPEC

    expect(check).to be_ok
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

        ## History

        - 2026-08-17 — planned: a plan.
      DOC

      expect(check).to be_ok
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

        ## History

        - 2026-08-17 — planned: a plan.
      DOC
      write "spec/system/onboarding_spec.rb", <<~SPEC
        RSpec.describe "Onboarding", type: :system do
          it "lands on the checklist", intent: "onboarding#I1" do
            expect(page).to have_text("Reply")
          end
        end
      SPEC

      expect(check).to be_ok
      expect(codes).to eq(["tag/in-flight"])
    end
  end

  describe "the planned history entry, with require_plan" do
    before { write ".spec_guard.yml", "require_plan: true\n" }

    def planned(history)
      capability "onboarding", <<~DOC
        ---
        status: planned
        intent:
          - id: I1
            clause: A new member lands on the checklist.
        ---
        # Onboarding

        ## History

        #{history}
      DOC
    end

    it "fails a planned doc whose history has no planned entry" do
      planned "- 2026-08-10 — shaped: a brainstorm."

      expect(check).not_to be_ok
      expect(codes).to eq(["history/unplanned"])
      expect(check.findings.first.line).to eq(9), "the offence should point at the history heading"
    end

    it "fails a planned doc with no history section" do
      capability "onboarding", <<~DOC
        ---
        status: planned
        intent:
          - id: I1
            clause: A new member lands on the checklist.
        ---
        # Onboarding
      DOC

      expect(codes).to eq(["history/unplanned"])
    end

    it "does not count the word planned outside the event slot" do
      planned "- 2026-08-10 — shaped: checklist planned for later."

      expect(codes).to eq(["history/unplanned"])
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

        ## History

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

      expect(check).to be_ok
      expect(codes).to eq(["clause/in-flight"])
    end

    # The status must not become a blanket pass: ten proven clauses and one
    # new one would otherwise lose their protection for the whole plan.
    it "still fails a row the doc already had, once that row breaks" do
      amending proven_and_new

      expect(check).not_to be_ok
      expect(codes).to contain_exactly("evaluation/missing-file", "clause/in-flight")
    end

    it "warns on a tag for a clause with no row yet, and fails one for a clause that has rows" do
      amending proven_and_new
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
            expect(page).to have_text("Reply")
          end
        end
      SPEC
      write "spec/requests/comments_spec.rb", <<~SPEC
        RSpec.describe "Comments", type: :request do
          it "nests a reply", intent: "comment_threads#I2" do
            expect(page).to have_text("Reply")
          end

          it "accepts a reply", intent: "comment_threads#I1" do
            expect(page).to have_text("Reply")
          end
        end
      SPEC

      expect(check.findings.map { |f| [f.code, f.path] }).to contain_exactly(
        ["clause/in-flight", "docs/capabilities/comment_threads.md"],
        ["tag/in-flight", "spec/requests/comments_spec.rb"],
        ["tag/undeclared", "spec/requests/comments_spec.rb"]
      )
    end

    it "warns when the plan it names is no longer on disk" do
      amending <<~YAML
        - id: I1
          clause: A reader can reply at any depth.
      YAML
      FileUtils.rm(File.join(app, "docs/plans/2026-09-18-threads.md"))

      expect(check).to be_ok
      expect(codes).to contain_exactly("status/plan-missing", "clause/in-flight")
    end

    it "warns when the plan it names is a directory rather than a plan" do
      amending <<~YAML, plan: "plan: docs/plans/"
        - id: I1
          clause: A reader can reply at any depth.
      YAML

      expect(check).to be_ok
      expect(codes).to contain_exactly("status/plan-missing", "clause/in-flight")
    end

    # Planning sets `amending` with the first new clause, before approval can
    # write the line, so a missing one must not fail a planning session.
    it "warns when no planned entry names its plan, with require_plan" do
      write ".spec_guard.yml", "require_plan: true\n"
      capability "comment_threads", <<~DOC
        ---
        status: amending
        plan: docs/plans/2026-09-18-threads.md
        intent:
          - id: I1
            clause: A reader can reply at any depth.
        ---
        # Comment threads

        ## History

        - 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.
        - 2026-08-01 — planned: docs/plans/2026-08-01-comment-threads.md.
      DOC

      expect(check).to be_ok
      expect(codes).to contain_exactly("history/unplanned", "clause/in-flight")
      expect(check.findings.find { |f| f.code == "history/unplanned" }.severity).to eq(:warning)
    end

    it "needs no plan" do
      amending <<~YAML, plan: ""
        - id: I1
          clause: A reader can reply at any depth.
      YAML

      expect(check).to be_ok
      expect(codes).to eq(["clause/in-flight"])
    end

    it "fails without a plan, with require_plan" do
      write ".spec_guard.yml", "require_plan: true\n"
      amending <<~YAML, plan: ""
        - id: I1
          clause: A reader can reply at any depth.
      YAML

      expect(check).not_to be_ok
      expect(codes).to contain_exactly("status/plan-unnamed", "clause/in-flight")
    end
  end

  describe "document structure" do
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

      expect(codes).to eq(["clause/duplicate-id"])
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

      expect(codes).to eq(["clause/dangling-supersession"])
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

      expect(codes).to eq(["doc/malformed"])
    end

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

      expect(codes).to eq(["doc/nested"])
    end

    it "fails a doc with no frontmatter at all" do
      capability "bare", "# Bare\n\nJust prose.\n"

      expect(codes).to eq(["doc/malformed"])
    end

    it "keeps checking the rest of the tree when one doc is broken" do
      proven_tree
      capability "bare", "# Bare\n"

      expect(codes).to eq(["doc/malformed"])
    end
  end

  # `guard: true` names no clause, so a green run here would claim a check that
  # did not happen.
  it "refuses to pass an app that has guarded examples and no clauses" do
    write "spec/models/order_spec.rb", <<~SPEC
      RSpec.describe Order do
        it("refuses an overdraft", guard: true) { expect(order).to be_refused }
      end
    SPEC

    expect { check }.to raise_error(SpecGuard::Error, /no capability docs.*spec_guard diff/m)
  end

  it "counts the examples it does not cover" do
    proven_tree
    write "spec/models/order_spec.rb", <<~SPEC
      RSpec.describe Order do
        it("refuses an overdraft", guard: true) { expect(order).to be_refused }
      end
    SPEC

    expect(check).to have_attributes(ok?: true, standalone: 1)
  end
end

# frozen_string_literal: true

require "spec_helper"

# Every example builds a real repository: the baseline is a commit, and the
# change under test is the working tree.
RSpec.describe SpecGuard::Diff do
  def diff(base: "HEAD") = described_class.new(project, base: base).call

  def codes(...) = diff(...).findings.map(&:code)

  def message_for(code) = diff.findings.find { |finding| finding.code == code }&.message.to_s

  # One built capability, one active clause, one tagged example proving it —
  # committed. Each example then breaks exactly one thing about it.
  def committed_baseline(status: "built", clause: "A reader can reply to any comment.")
    init_repository
    capability "comment_threads", <<~DOC
      ---
      status: #{status}
      intent:
        - id: I1
          clause: #{clause}
          evaluations:
            - spec/system/comment_threads_spec.rb
      ---
      # Comment threads

      ## Shape

      - Replies are `Comment` records with a `parent_id`.

      ## History

      - 2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.
    DOC

    write "spec/system/comment_threads_spec.rb", <<~SPEC
      RSpec.describe "Comment threads", type: :system do
        it "lets a reader reply", intent: "comment_threads#I1" do
          visit post_path(post)
          expect(page).to have_content("Replied")
        end
      end
    SPEC

    commit
  end

  # Rewrites the whole doc; every example that changes intent goes through here
  # so the diff under test is the frontmatter and nothing else.
  def rewrite_capability(intent:, status: "built",
                         history: ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md."])
    capability "comment_threads", <<~DOC
      ---
      status: #{status}
      intent:
      #{intent.chomp.gsub(/^/, '  ')}
      ---
      # Comment threads

      ## Shape

      - Replies are `Comment` records with a `parent_id`.

      ## History

      #{history.map { |line| "- #{line}" }.join("\n")}
    DOC
  end

  describe "a change that leaves the record alone" do
    it "reports nothing when nothing moved" do
      committed_baseline

      result = diff

      expect(result).to be_clean
      expect(result.capabilities).to eq(1)
    end

    it "stays silent while the record grows" do
      committed_baseline
      rewrite_capability(
        intent: <<~YAML,
          - id: I1
            clause: A reader can reply to any comment.
            evaluations:
              - spec/system/comment_threads_spec.rb
          - id: I2
            clause: A reader can delete their own comment.
            evaluations:
              - spec/system/comment_threads_spec.rb
        YAML
        history: ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.",
                  "2026-09-01 — amended: I2 added."]
      )
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
            visit post_path(post)
            expect(page).to have_content("Replied")
          end

          it "lets a reader delete", intent: "comment_threads#I2" do
            expect(page).to have_content("Deleted")
          end
        end
      SPEC

      expect(codes).to be_empty
    end

    # The invariant the whole tool is sold on. Pairing examples by position
    # inside a file would break it for every insertion above an existing one.
    it "stays silent when a new tagged example is inserted above an untouched one" do
      committed_baseline
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a subscriber reply", intent: "comment_threads#I1" do
            expect(page).to have_content("Subscribed")
          end

          it "lets a reader reply", intent: "comment_threads#I1" do
            visit post_path(post)
            expect(page).to have_content("Replied")
          end
        end
      SPEC

      expect(codes).to be_empty
    end

    it "has nothing to compare when the tree is new on this branch" do
      init_repository
      write "README.md", "an app with no primitives yet\n"
      commit
      capability "comment_threads", <<~DOC
        ---
        status: shaping
        intent:
          - id: I1
            clause: A reader can reply to any comment.
        ---
        # Comment threads

        ## History

        - 2026-08-07 — shaped: a brainstorm.
      DOC

      expect(codes).to be_empty
    end
  end

  describe "intent" do
    it "notices a clause reworded in place under the same id" do
      committed_baseline
      rewrite_capability(intent: <<~YAML)
        - id: I1
          clause: A signed-in reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML

      expect(codes).to eq(["intent/rewritten"])

      finding = diff.findings.find { |candidate| candidate.code == "intent/rewritten" }
      expect(finding.details.map(&:text)).to include("A reader can reply to any comment.")
        .and include("A signed-in reader can reply to any comment.")
    end

    it "leaves an in-place edit alone while the doc is still shaping" do
      committed_baseline(status: "shaping")
      rewrite_capability(status: "shaping", intent: <<~YAML)
        - id: I1
          clause: A signed-in reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML

      expect(codes).to be_empty
    end

    # Anyone who edits the clause can write the entry as well.
    it "still notices it when a new history entry names the clause" do
      committed_baseline
      rewrite_capability(
        intent: <<~YAML,
          - id: I1
            clause: A signed-in reader can reply to any comment.
            evaluations:
              - spec/system/comment_threads_spec.rb
        YAML
        history: ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.",
                  "2026-09-01 — amended: I1 narrowed to signed-in readers."]
      )

      expect(codes).to eq(["intent/rewritten"])
    end

    it "keeps the commands from rewording a promise that is merged, whatever its status is now" do
      committed_baseline
      spec_guard("status", "comment_threads", "shaping")

      expect(spec_guard("reword", "comment_threads#I1", "Nobody can reply."))
        .to match([2, "", /already agreed/])
    end

    it "notices new words in a clause that is no longer active" do
      committed_baseline
      spec_guard("supersede", "comment_threads#I1", "Only members can reply.")
      commit
      path = "docs/capabilities/comment_threads.md"
      write path, read(path).sub("A reader can", "Nobody can")

      expect(codes).to eq(["intent/rewritten"])
    end

    it "notices a clause deleted outright" do
      committed_baseline
      rewrite_capability(intent: <<~YAML)
        - id: I2
          clause: A reader can delete their own comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader delete", intent: "comment_threads#I2" do
            expect(page).to have_content("Deleted")
          end
        end
      SPEC

      expect(codes).to include("intent/vanished")
      expect(message_for("intent/vanished")).to include("superseded_by")
    end

    it "notices a supersession, and does not also report the proof it retired" do
      committed_baseline
      rewrite_capability(
        intent: <<~YAML,
          - id: I1
            clause: A reader can reply to any comment.
            superseded_by: [ I2 ]
            superseded_on: 2026-09-18
          - id: I2
            clause: A reader can reply at any depth.
            evaluations:
              - spec/system/comment_threads_spec.rb
        YAML
        history: ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.",
                  "2026-09-18 — amended: I1 superseded by I2."]
      )
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply at depth", intent: "comment_threads#I2" do
            expect(page).to have_content("Replied")
          end
        end
      SPEC

      expect(codes).to eq(["intent/deactivated"])
    end
  end

  describe "evaluations" do
    it "notices an active clause losing a proof" do
      committed_baseline
      rewrite_capability(intent: <<~YAML)
        - id: I1
          clause: A reader can reply to any comment.
      YAML

      expect(codes).to include("evaluation/dropped")
    end

    # Not a loss of coverage — the clause is proven somewhere else, and saying
    # it is "proven by less" would be false.
    it "separates a same-layer file swap from a dropped evaluation" do
      committed_baseline
      rewrite_capability(intent: <<~YAML)
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/system/replies_spec.rb
      YAML
      write "spec/system/replies_spec.rb", <<~SPEC
        RSpec.describe "Replies", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
            expect(page).to have_content("Replied")
          end
        end
      SPEC

      expect(codes).to include("evaluation/moved")
      expect(codes).not_to include("evaluation/dropped", "evaluation/relayered")
    end

    it "notices proof moving to a layer that may not hold it" do
      committed_baseline
      rewrite_capability(intent: <<~YAML)
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/models/comment_spec.rb
      YAML
      write "spec/models/comment_spec.rb", <<~SPEC
        RSpec.describe Comment do
          it "replies", intent: "comment_threads#I1" do
            expect(comment.replies).to be_present
          end
        end
      SPEC

      expect(codes).to include("evaluation/relayered")
      expect(codes).not_to include("evaluation/dropped")
    end
  end

  describe "proof" do
    it "notices a tagged example that is gone while its clause is still active" do
      committed_baseline
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
        end
      SPEC

      expect(codes).to include("proof/removed")
    end

    it "notices an example that kept its tag and lost its assertions" do
      committed_baseline
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
            visit post_path(post)
          end
        end
      SPEC

      expect(codes).to eq(["proof/weakened"])
    end

    it "notices an example whose body changed without losing assertions" do
      committed_baseline
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
            visit post_path(other_post)
            expect(page).to have_content("Replied")
          end
        end
      SPEC

      expect(codes).to eq(["proof/changed"])
    end

    # A `{ … }` example has no `end` of its own; delimiting it by indentation
    # alone runs the body on to some later example's `end`, so every sibling
    # added below reads as a change to it.
    it "does not read a brace-bodied example as changed when a sibling is added below it" do
      init_repository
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

        - 2026-08-07 — built: a plan.
      DOC
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it("lets a reader reply", intent: "comment_threads#I1") { expect(page).to have_content("Replied") }
        end
      SPEC
      commit

      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it("lets a reader reply", intent: "comment_threads#I1") { expect(page).to have_content("Replied") }

          it "does something unrelated" do
            expect(page).to have_content("Other")
          end
        end
      SPEC

      expect(codes).to be_empty
    end

    it "reports a removal and a weakening in the same file" do
      init_repository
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

        - 2026-08-07 — built: a plan.
      DOC
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply", intent: "comment_threads#I1" do
            expect(page).to have_content("Replied")
          end

          it "lets a reader reply at depth", intent: "comment_threads#I1" do
            expect(page).to have_css(".reply .reply")
            expect(page).to have_content("Nested")
          end
        end
      SPEC
      commit

      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          it "lets a reader reply at depth", intent: "comment_threads#I1" do
            expect(page).to have_css(".reply .reply")
          end
        end
      SPEC

      expect(codes).to contain_exactly("proof/removed", "proof/weakened")
    end

    it "ignores re-nesting that leaves the example itself untouched" do
      committed_baseline
      write "spec/system/comment_threads_spec.rb", <<~SPEC
        RSpec.describe "Comment threads", type: :system do
          context "when signed in" do
            it "lets a reader reply", intent: "comment_threads#I1" do
              visit post_path(post)
              expect(page).to have_content("Replied")
            end
          end
        end
      SPEC

      expect(codes).to be_empty
    end
  end

  # No capability doc anywhere: the simplest way to use the gem.
  describe "an example that proves several clauses" do
    let(:path) { "spec/linked_spec.rb" }
    let(:linked) { 'it("ships", intent: %w[orders#I2 orders#I1]) { expect(1).to eq(1) }' }

    def edit(to)
      init_repository
      clauses = %w[I1 I2].map { |id| "  - {id: #{id}, clause: Ships., evaluations: [#{path}]}\n" }.join
      capability "orders", "---\nstatus: built\nintent:\n#{clauses}---\n# Orders\n\n## History\n\n- 2026-08-07 — x.\n"
      write path, "RSpec.describe(1) do\n#{linked}\nend\n"
      commit
      write path, "RSpec.describe(1) do\n#{to}\nend\n"
      diff.findings.select { |finding| finding.path == path }.map(&:message)
    end

    it "is reported once when it changes, with each clause" do
      expect(edit(linked.sub("eq(1)", "eq(2)"))).to match([/\A“ships”, which proves orders#I2 and orders#I1, changed/])
    end

    it "is reported once when it is gone" do
      expect(edit("")).to match([/\A“ships”, which proves orders#I2 and orders#I1, is gone/])
    end

    it "names only the clause whose tag it lost" do
      expect(edit(linked.sub("orders#I2 ", ""))).to match([/\A“ships”, which proves orders#I2, .*lost its tag/])
    end
  end

  describe "an example guarded with `guard: true`" do
    def guarded(body = "expect(order).to be_refused", options: ", guard: true", name: "refuses an overdraft")
      <<~SPEC
        RSpec.describe Order do
          it "#{name}"#{options} do
            #{body}
          end
        end
      SPEC
    end

    before do
      init_repository
      write "spec/models/order_spec.rb", guarded
      commit
    end

    it "is silent while nothing changes" do
      expect(codes).to be_empty
    end

    it "notices that the example is gone, by name" do
      delete "spec/models/order_spec.rb"

      expect(codes).to eq(["proof/removed"])
      expect(message_for("proof/removed")).to include("refuses an overdraft")
    end

    it "notices that the tag is gone" do
      write "spec/models/order_spec.rb", guarded(options: "")

      expect(codes).to eq(["proof/removed"])
    end

    it "notices a lost assertion" do
      write "spec/models/order_spec.rb", guarded("order.submit")

      expect(codes).to eq(["proof/weakened"])
    end

    it "notices a change that keeps the assertions" do
      write "spec/models/order_spec.rb", guarded("expect(order).to be_present")

      expect(codes).to eq(["proof/changed"])
    end

    [", guard: true, skip: true", ", :skip, guard: true"].each do |options|
      it "notices that the example is skipped with `#{options}`" do
        write "spec/models/order_spec.rb", guarded(options: options)

        expect(codes).to eq(["proof/skipped"])
      end
    end

    it "notices that the example is skipped by its name, its body or its group" do
      skipped = [guarded.sub("  it ", "  xit "), guarded("skip\n    expect(order).to be_refused"),
                 guarded.sub("RSpec.describe", "RSpec.xdescribe")]

      found = skipped.map do |body|
        write "spec/models/order_spec.rb", body
        codes
      end

      expect(found).to all(eq(["proof/skipped"]))
    end

    it "is silent about comments, blank lines and a new clause" do
      write "spec/models/order_spec.rb",
            guarded("# why\n\n    expect(order).to be_refused # here", options: ', guard: "orders#I1"')

      expect(codes).to be_empty
    end

    it "is silent when the example moves whole to another file" do
      delete "spec/models/order_spec.rb"
      write "spec/requests/orders_spec.rb", guarded

      expect(codes).to be_empty
    end

    it "is silent when a guarded sibling is added above" do
      sibling = %(  it("ships", guard: true) { expect(order).to be_shipped }\n)
      write "spec/models/order_spec.rb", guarded.sub("do\n", "do\n#{sibling}")

      expect(codes).to be_empty
    end

    it "tells it apart from a clause's example of the same name" do
      capability "orders", <<~DOC
        ---
        intent:
          - id: I1
            clause: An order never exceeds the credit limit.
            evaluations: [spec/models/order_spec.rb]
        ---
      DOC
      write "spec/models/order_spec.rb", <<~SPEC
        RSpec.describe Order do
          it("refuses", guard: "orders#I1") { expect(1).to eq(1) }
          context("when late") { it("refuses", guard: true) { expect(2).to eq(2) } }
        end
      SPEC
      commit

      expect(codes).to be_empty
    end

    it "covers every example in a guarded group" do
      group = <<~SPEC
        RSpec.describe Order, :guard do
          it("ships") { expect(1).to eq(1) }
          it("bills") { expect(2).to eq(2) }
        end
      SPEC
      write "spec/models/order_spec.rb", group
      commit
      write "spec/models/order_spec.rb", group.sub(/^.*bills.*\n/, "")

      expect(diff.findings.map(&:message)).to contain_exactly(include("“bills” is gone"))
    end
  end

  describe "the record itself" do
    it "notices a capability doc that was deleted" do
      committed_baseline
      FileUtils.rm(File.join(app, "docs/capabilities/comment_threads.md"))
      FileUtils.mkdir_p(File.join(app, "docs/capabilities"))

      expect(codes).to include("doc/removed")
    end

    it "notices a status downgrade that drops a coverage obligation" do
      committed_baseline
      rewrite_capability(status: "deprecated", intent: <<~YAML)
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML

      expect(codes).to eq(["status/downgraded"])
    end

    # The fallback rank for an unrecognised status has to sit *below* every
    # valid one: a typo sheds every obligation `built` carried, and ranking it
    # above `built` would report the most consequential edit as no change.
    it "notices a status replaced with one it does not recognise" do
      committed_baseline
      rewrite_capability(status: "wip", intent: <<~YAML)
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML

      expect(codes).to eq(["status/downgraded"])
    end

    # Comparing an unparseable doc reports every clause as a deletion — a
    # cascade that describes one broken edit as a series of decisions.
    it "says a doc stopped parsing instead of reporting its clauses as deleted" do
      committed_baseline
      capability "comment_threads", <<~DOC
        ---
        status: built
        intent:
          - id: I1
           clause: broken: yaml: here
        ---
        # Comment threads
      DOC

      expect(codes).to eq(["doc/unreadable"])
    end

    describe "with two history entries" do
      let(:entries) do
        ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.", "2026-09-01 — amended: later."]
      end
      let(:intent) do
        "- id: I1\n  clause: A reader can reply to any comment.\n  " \
          "evaluations:\n    - spec/system/comment_threads_spec.rb\n"
      end

      before do
        committed_baseline
        rewrite_capability(intent: intent, history: entries)
        commit
      end

      it "notices them reordered" do
        rewrite_capability(intent: intent, history: entries.reverse)

        expect(codes).to eq(["history/rewritten"])
      end

      it "notices one of two identical entries deleted" do
        rewrite_capability(intent: intent, history: [*entries, entries.last])
        commit
        rewrite_capability(intent: intent, history: entries)

        expect(codes).to eq(["history/rewritten"])
      end

      # What a merge leaves when both branches added an entry.
      it "accepts a new entry between them" do
        rewrite_capability(intent: intent, history: [entries.first, "2026-09-02 — A note.", entries.last])

        expect(codes).to be_empty
      end
    end

    it "notices an edit to an existing history entry" do
      committed_baseline
      rewrite_capability(
        intent: <<~YAML,
          - id: I1
            clause: A reader can reply to any comment.
            evaluations:
              - spec/system/comment_threads_spec.rb
        YAML
        history: ["2026-08-07 — built: some other plan."]
      )

      expect(codes).to eq(["history/rewritten"])
    end

    it "reads built → amending as the record working, not a downgrade" do
      committed_baseline
      rewrite_capability(status: "amending",
                         history: ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.",
                                   "2026-09-18 — planned: docs/plans/2026-09-18-threads.md."],
                         intent: <<~YAML)
                           - id: I1
                             clause: A reader can reply to any comment.
                             evaluations:
                               - spec/system/comment_threads_spec.rb
                           - id: I2
                             clause: Replies nest under their parent.
                         YAML

      expect(codes).to be_empty
    end

    it "notices amending → planned as the downgrade it is" do
      committed_baseline(status: "amending")
      rewrite_capability(status: "planned", intent: <<~YAML)
        - id: I1
          clause: A reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML

      expect(codes).to eq(["status/downgraded"])
    end

    it "notices an amendment closed out, so a reviewer checks its rows" do
      committed_baseline(status: "amending")
      rewrite_capability(status: "built",
                         history: ["2026-08-07 — built: docs/plans/2026-08-05-comment-threads.md.",
                                   "2026-09-20 — amended: docs/plans/2026-09-18-threads.md."],
                         intent: <<~YAML)
                           - id: I1
                             clause: A reader can reply to any comment.
                             evaluations:
                               - spec/system/comment_threads_spec.rb
                         YAML

      expect(codes).to eq(["status/closed-out"])
    end

    it "notices a clause reworded in place while its doc is amending" do
      committed_baseline(status: "amending")
      rewrite_capability(status: "amending", intent: <<~YAML)
        - id: I1
          clause: A signed-in reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML

      expect(codes).to eq(["intent/rewritten"])
    end
  end

  it "compares every line of a history entry, however it is wrapped" do
    committed_baseline
    path = "docs/capabilities/comment_threads.md"
    write path, "#{read(path)}- 2026-08-08 — history: one\n  two three.\n"
    commit

    write path, read(path).sub("one\n  two", "one two\n ")
    expect(codes).to be_empty
    write path, read(path).sub("three", "four")
    expect(codes).to eq(["history/rewritten"])
  end

  describe "the comparison point" do
    it "compares against the merge base, not the tip of the base branch" do
      committed_baseline
      trunk = git("rev-parse", "--abbrev-ref", "HEAD").strip
      git "checkout", "--quiet", "-b", "feature"
      rewrite_capability(intent: <<~YAML)
        - id: I1
          clause: A signed-in reader can reply to any comment.
          evaluations:
            - spec/system/comment_threads_spec.rb
      YAML
      commit "amend intent"

      expect(codes(base: "HEAD")).to be_empty, "the change is committed, so HEAD sees nothing"
      expect(codes(base: trunk)).to eq(["intent/rewritten"])
    end

    it "refuses a base that does not resolve" do
      committed_baseline

      expect { diff(base: "no-such-ref") }.to raise_error(SpecGuard::Error, /cannot resolve/)
    end

    it "says so outside a git repository" do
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
      DOC

      expect { diff }.to raise_error(SpecGuard::Error, /not a git repository/)
    end
  end

  describe "how the earlier revision is read" do
    let(:body) { "RSpec.describe(1) { it(\"ships\", guard: true) { expect(1).to eq(1) } }\n" }

    before do
      init_repository
      write "spec/order_spec.rb", body
    end

    it "includes folders that git leaves out of an archive" do
      write ".gitattributes", "/spec export-ignore\n"
      commit
      write "spec/order_spec.rb", ""

      expect(codes).to eq(["proof/removed"])
    end

    it "reads file names of any kind" do
      paths = ["spec/a b_spec.rb", "spec/é_spec.rb", "spec/-x_spec.rb", "spec/n\nl_spec.rb"]
      paths.each { |path| write path, body }
      commit
      paths.each { |path| write path, "" }

      expect(codes).to eq(["proof/removed"] * 4)
    end

    it "looks where the specs were, when the settings moved them out of sight" do
      commit
      write ".spec_guard.yml", "specs: other\n"

      expect(message_for("proof/removed")).to include("is no longer watched: `specs:` is now other")
    end

    it "follows a spec file that is a symbolic link" do
      write "shared/order.rb", body
      File.symlink("../shared/order.rb", File.join(app, "spec/linked_spec.rb"))
      commit
      write "shared/order.rb", body.sub("eq(1)", "eq(2)")

      expect(diff.findings.map { |finding| [finding.path, finding.code] })
        .to eq([["spec/linked_spec.rb", "proof/changed"]])
    end

    it "refuses a folder that is a symbolic link" do
      FileUtils.mv(File.join(app, "spec"), File.join(app, "real"))
      File.symlink("real", File.join(app, "spec"))
      commit

      expect(spec_guard("diff")).to match([2, "", /spec is behind a symbolic link/])
    end

    it "warns that a file it compared is not valid Ruby" do
      commit
      write "spec/order_spec.rb", body.sub("eq(1)", "eq(1")

      expect(codes).to include("spec/invalid")
    end
  end

  describe "examples that look alike" do
    def compared(before, after)
      init_repository
      write "spec/order_spec.rb", "RSpec.describe(1) do\n#{before}\nend\n"
      commit
      write "spec/order_spec.rb", "RSpec.describe(1) do\n#{after}\nend\n"
      codes
    end

    let(:twin) { 'it("a", guard: true) { expect(1).to eq(1) }' }

    it "notices one of two equal examples that is gone" do
      expect(compared("#{twin}\n#{twin}", twin)).to eq(["proof/removed"])
    end

    it "lets one example stand for only one that moved away" do
      init_repository
      write "spec/a_spec.rb", "#{twin}\n#{twin}\n"
      commit
      write "spec/a_spec.rb", ""
      write "spec/b_spec.rb", twin

      expect(codes).to eq(["proof/removed"])
    end

    it "tells two of the same name apart by their groups" do
      groups = %w[p q].map { |name| "context(\"#{name}\") { let(:x) { :#{name} }\n#{twin.sub('1)', 'x)')} }" }

      expect(compared(groups.join("\n"), groups.reverse.join("\n"))).to be_empty
    end
  end

  describe "the whole suite, with `all`" do
    let(:path) { "spec/models/order_spec.rb" }
    let(:body) do
      <<~SPEC
        RSpec.describe Order do
          it("ships") { expect(1).to eq(1) }
          it("bills") { expect(2).to eq(2) }
          it("prints", guard: false) { expect(3).to eq(3) }
          it("refuses", guard: true) { expect(4).to eq(4) }
        end
      SPEC
    end

    def all = described_class.new(project, all: true).call.findings.map { |finding| [finding.code, finding.message] }

    before do
      init_repository
      write path, body
      commit
    end

    {
      "an edit" => ["eq(1)", "eq(5)"],
      "a new name" => %w[ships sends],
      "a new tag" => ['"ships"', '"ships", guard: true'],
      "a new example" => ["  it(\"ships", "  it(\"new\") { expect(6).to eq(6) }\n  it(\"ships"],
      "the loss of an example with `guard: false`" => [/^.*prints.*\n/, ""]
    }.each do |change, (from, to)|
      it "says nothing about #{change}" do
        write path, body.sub(from, to)

        expect(all).to be_empty
      end
    end

    it "notices an example that is gone, even when another takes its place" do
      write path, body.sub(/^.*ships.*$/, '  it("sings") { expect(7).to eq(7) }')

      expect(all).to eq([["proof/removed", "“ships” is gone from this file"]])
    end

    it "notices an example that is skipped or lost assertions" do
      write path, body.sub('it("ships")', 'xit("ships")').sub("expect(2).to eq(2)", "true")

      expect(all.map(&:first)).to eq(["proof/skipped", "proof/weakened"])
    end

    it "still notices any change to a guarded example" do
      write path, body.sub("eq(4)", "eq(5)")

      expect(all.map(&:first)).to eq(["proof/changed"])
    end

    it "follows an example that moved whole to another file" do
      write path, body.sub(/^.*ships.*\n/, "")
      write "spec/models/shipping_spec.rb", "RSpec.describe(1) do\n  it(\"ships\") { expect(1).to eq(1) }\nend\n"

      expect(all).to be_empty
    end

    it "needs no tag, and can be the default" do
      write path, 'it("ships") { expect(1).to eq(1) }'
      commit
      expect(spec_guard("diff").first).to eq(2)
      expect(spec_guard("diff", "--all")).to match([0, /no spec got weaker/, ""])

      write ".spec_guard.yml", "all: true\n"
      expect(spec_guard("diff").first).to eq(0)
      expect(spec_guard("diff", "--no-all").first).to eq(2)
    end

    it "refuses when there is nothing to compare" do
      delete path
      commit

      expect(spec_guard("diff", "--all")).to match([2, "", %r{no examples in spec/}])
    end
  end
end

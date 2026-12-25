# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::CapabilityEditor do
  def editor = described_class.new(project, today: Date.new(2026, 12, 25))

  def reference(text) = SpecGuard::Reference.parse!(text)

  def doc = read("docs/capabilities/orders.md")

  def orders(status: "built")
    capability "orders", <<~DOC
      ---
      # Owned by the payments team.
      status: #{status}
      intent:
        - id: I1
          clause: An order never exceeds the credit limit. # agreed with finance
          evaluations:
            - spec/models/order_spec.rb
        - id: I2
          clause: >-
            A buyer can cancel an order
            until it ships.

      ---
      # Orders

      ## Shape

      - Money is stored in cents.

      ## History

      - 2026-08-07 — built.

      ## Notes

      Kept.
    DOC
    write "spec/models/order_spec.rb", <<~SPEC
      RSpec.describe Order do
        it("refuses an overdraft", guard: "orders#I1") { expect(order).to be_refused }
      end
    SPEC
  end

  describe "#add" do
    it "writes the doc with its first clause" do
      editor.add("credit_notes", "A buyer can: ask for   a refund.")

      expect(read("docs/capabilities/credit_notes.md")).to eq(<<~DOC)
        ---
        status: built
        intent:
          - id: I1
            clause: 'A buyer can: ask for a refund.'
        ---
        # Credit notes

        ## History

        - 2026-12-25 — added: I1.
      DOC
    end

    it "adds a clause and its history entry, and changes nothing else" do
      orders
      before = doc

      expect(editor.add("orders", "Yes").first).to eq("orders#I3  Yes")
      expect(doc.lines - before.lines).to eq(["  - id: I3\n", "    clause: 'Yes'\n", "- 2026-12-25 — added: I3.\n"])
      expect(before.lines - doc.lines).to be_empty
      expect(project.capability("orders").clause("I3").text).to eq("Yes")
    end

    it "never reuses the id of a retired clause" do
      orders
      editor.retire(reference("orders#I2"))

      expect(editor.add("orders", "Another promise.").first).to start_with("orders#I3")
    end

    it "starts a new doc as shaping when plans are required" do
      write ".spec_guard.yml", "require_plan: true\n"
      editor.add("orders", "A promise.")

      expect(project.capability("orders").status).to eq("shaping")
    end

    it "refuses a name that a tag could not hold" do
      expect { editor.add("../orders", "A promise.") }.to raise_error(SpecGuard::Error, /not a name/)
    end

    it "refuses an empty clause" do
      expect { editor.add("orders", "  ") }.to raise_error(SpecGuard::Error, /empty/)
    end

    it "refuses to edit a doc it cannot read" do
      capability "orders", "# Orders\n"

      expect { editor.add("orders", "A promise.") }.to raise_error(SpecGuard::Error, /must be fixed first/)
      expect(doc).to eq("# Orders\n")
    end
  end

  describe "#supersede" do
    it "keeps the old clause, links the new one and records why" do
      orders
      editor.supersede(reference("orders#I1"), "An order can exceed the limit once.", why: "Finance asked")

      old, _, new = project.capability("orders").clauses
      expect(old).to have_attributes(ended: "superseded by I3", evaluations: [])
      expect(new).to have_attributes(id: "I3", text: "An order can exceed the limit once.")
      expect(project.capability("orders").history.last)
        .to eq("2026-12-25 — amended: I1 superseded by I3. Finance asked")
      expect(doc).to include("## Notes\n\nKept.\n", "# Owned by the payments team.")
    end

    it "says which examples to retag" do
      orders

      expect(editor.supersede(reference("orders#I1"), "Another promise."))
        .to include("  spec_guard tag spec/models/order_spec.rb:2 'orders#I3'")
    end

    it "refuses a clause that is no longer active" do
      orders
      editor.retire(reference("orders#I1"))

      expect { editor.supersede(reference("orders#I1"), "Another promise.") }
        .to raise_error(SpecGuard::Error, /already retired/)
    end
  end

  it "retires a clause and records why" do
    orders
    editor.retire(reference("orders#I2"), why: "Never shipped.")

    expect(project.capability("orders").clause("I2").retired_on).to eq(Date.new(2026, 12, 25))
    expect(project.capability("orders").history.last).to eq("2026-12-25 — amended: I2 retired. Never shipped.")
  end

  it "rewords a clause only while its doc is shaping" do
    orders(status: "shaping")
    editor.reword(reference("orders#I2"), "A buyer can cancel an unshipped order.", why: "Clearer.")
    expect(project.capability("orders").clause("I2").text).to eq("A buyer can cancel an unshipped order.")
    expect(project.capability("orders").history.last).to eq("2026-12-25 — reworded: I2. Clearer.")

    orders(status: "built")
    expect { editor.reword(reference("orders#I2"), "Another.") }.to raise_error(SpecGuard::Error, /supersede/)
  end

  it "adds a history entry to the end of its section" do
    orders
    editor.history("orders", "Rejected a separate Refund model.")

    expect(doc).to include(<<~DOC)
      - 2026-08-07 — built.
      - 2026-12-25 — Rejected a separate Refund model.

      ## Notes
    DOC
  end

  it "adds the history section when the doc has none" do
    capability "orders", "---\nintent:\n  - id: I1\n    clause: A promise.\n---\n# Orders\n"
    editor.history("orders", "Noted.")

    expect(doc).to end_with("# Orders\n\n## History\n\n- 2026-12-25 — Noted.\n")
  end

  describe "#sync" do
    it "adds and removes files to match the tags" do
      orders
      write "spec/requests/orders_spec.rb", 'it("cancels", guard: %w[orders#I1 orders#I2]) { expect(1).to eq(1) }'
      delete "spec/models/order_spec.rb"

      expect(editor.sync).to contain_exactly(
        "orders#I1: + spec/requests/orders_spec.rb, - spec/models/order_spec.rb",
        "orders#I2: + spec/requests/orders_spec.rb"
      )
      expect(SpecGuard::Check.new(project).call.findings).to be_empty
    end

    it "leaves the list of a clause that lost its last proof, so that check still fails" do
      orders
      write "spec/models/order_spec.rb", "RSpec.describe(Order) { it(\"a\") { expect(1).to eq(1) } }"
      before = doc

      expect(editor.sync("orders").first).to include("no example is tagged")
      expect(doc).to eq(before)
      expect(SpecGuard::Check.new(project).call.findings.map(&:code)).to include("evaluation/untagged")
    end

    it "says so when there is nothing to do" do
      orders

      expect(editor.sync).to eq(["Every `evaluations:` list matches the tags"])
    end
  end

  describe "#status" do
    it "records each change once, with its plan and its reason" do
      orders
      write "docs/plans/a.md", "# Plan\n"
      write "spec/requests/orders_spec.rb", 'it("cancels", guard: "orders#I2") { expect(1).to eq(1) }'

      2.times { editor.status("orders", "amending", plan: "docs/plans/a.md", why: "Finance asked.") }
      2.times { editor.status("orders", "built") }

      expect(project.capability("orders").history.drop(1))
        .to eq(["2026-12-25 — amending: docs/plans/a.md. Finance asked.", "2026-12-25 — built: docs/plans/a.md."])
    end

    it "makes a proven doc built, filling its lists and removing its plan" do
      orders(status: "amending\nplan: docs/plans/a.md")
      write "docs/plans/a.md", "# Plan\n"
      write "spec/requests/orders_spec.rb", 'it("cancels", guard: "orders#I2") { expect(1).to eq(1) }'
      editor.status("orders", "built")

      expect(project.capability("orders")).to have_attributes(status: "built", plan: nil)
      expect(SpecGuard::Check.new(project).call.findings).to be_empty
    end

    it "refuses to call a doc built when `check` would fail" do
      orders(status: "amending")
      write "spec/requests/orders_spec.rb", "it(\"cancels\", guard: \"orders#I2\") { expect(1).to eq(1 }"

      expect { editor.status("orders", "built") }.to raise_error(SpecGuard::Error, /orders_spec.rb:1  this file is not/)
    end

    it "keeps the plan of an amending doc, and passes on what `check` would warn about" do
      orders
      write "docs/plans/a.md", "# Plan\n"
      write "spec/requests/orders_spec.rb", 'it("cancels", guard: "orders#I2") { cancels }'
      editor.status("orders", "amending", plan: "docs/plans/a.md")
      editor.status("orders", "amending")

      expect(project.capability("orders").plan).to eq("docs/plans/a.md")
      expect(editor.status("orders", "built")).to include(/has no assertion in this file/)
    end

    it "refuses to call a doc built while a clause is unproven" do
      orders(status: "amending")

      expect { editor.status("orders", "built") }.to raise_error(SpecGuard::Error, /I2  no example is tagged/)
    end

    it "names the plan of an amending doc when there is one" do
      orders
      write "docs/plans/a.md", "# Plan\n"

      editor.status("orders", "amending")
      expect(project.capability("orders").plan).to be_nil

      editor.status("orders", "amending", plan: "docs/plans/a.md")
      expect(project.capability("orders").plan).to eq("docs/plans/a.md")
    end

    it "asks for the plan when plans are required" do
      write ".spec_guard.yml", "require_plan: true\n"
      orders

      expect { editor.status("orders", "amending") }.to raise_error(SpecGuard::Error, /--plan/)
    end

    it "refuses a status it does not know" do
      orders

      expect { editor.status("orders", "done") }.to raise_error(SpecGuard::Error, /must be one of/)
    end
  end

  it "keeps Windows line endings" do
    orders
    write "docs/capabilities/orders.md", doc.gsub("\n", "\r\n")
    editor.add("orders", "Another promise.")

    expect(File.binread(File.join(app, "docs/capabilities/orders.md"))).not_to match(/[^\r]\n/)
  end
end

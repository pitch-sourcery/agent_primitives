# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::Config do
  def config(yaml)
    write ".spec_guard.yml", yaml
    described_class.load(app)
  end

  it "needs no file" do
    expect(described_class.load(app))
      .to have_attributes(docs: "docs/capabilities", specs: "spec", tag: "guard", require_plan: false)
  end

  it "keeps the defaults for what the file leaves out" do
    expect(config("docs: docs/primitives/capabilities/\n"))
      .to have_attributes(docs: "docs/primitives/capabilities", specs: "spec")
  end

  it "accepts an empty file" do
    expect(config("")).to eq(described_class.new)
  end

  {
    "doc: elsewhere\n" => /unknown settings: doc/,
    "tag: label\n" => /tag must be guard or intent/,
    "require_plan: maybe\n" => /require_plan must be true or false/,
    "- docs\n" => /must be a mapping/,
    "docs: [\n" => /not valid YAML/
  }.merge(["specs:", "specs: ../spec", "docs: /docs", "specs: ."].to_h { |yaml| [yaml, /is not a folder inside/] })
    .each do |yaml, message|
    it "refuses #{yaml.inspect}" do
      expect { config(yaml) }.to raise_error(SpecGuard::Error, message)
    end
  end

  it "accepts a hidden folder, and tidies the path" do
    expect(config("docs: ./.docs/promises/").docs).to eq(".docs/promises")
  end

  it "reads the docs, the headings and the tags of a tree with other names" do
    write ".spec_guard.yml", "docs: docs/primitives/capabilities\n"
    write "docs/primitives/capabilities/orders.md", <<~DOC
      ---
      status: built
      intent:
        - id: I1
          clause: An order never exceeds the credit limit.
          evaluations:
            - spec/orders_spec.rb
      ---
      # Orders

      ## Provenance

      - 2026-08-07 — built: a plan.
    DOC
    write "spec/orders_spec.rb", 'it("refuses", intent: "orders#I1") { expect(1).to eq(1) }'

    expect(SpecGuard::Check.new(project).call.findings).to be_empty
    expect(project.capability("orders").history).to eq(["2026-08-07 — built: a plan."])
  end
end

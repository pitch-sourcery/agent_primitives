# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::SpecFile do
  def file(source) = described_class.new("spec/orders_spec.rb", source)

  def example(source) = file(source).examples.first

  it "reads a guard and a clause under either name" do
    examples = file(<<~SPEC).examples
      it("a", guard: true) { expect(1).to eq(1) }
      it("b", :guard) { expect(1).to eq(1) }
      it("c", guard: "orders#I1") { expect(1).to eq(1) }
      it("d", intent: "orders#I1") { expect(1).to eq(1) }
      it("e", intent: %w[orders#I1 orders#I2]) { expect(1).to eq(1) }
      it("f") { expect(1).to eq(1) }
    SPEC

    expect(examples.map(&:guarded?)).to eq([true, true, true, true, true, false])
    expect(examples.map { |found| found.references.map(&:to_s) })
      .to eq([[], [], ["orders#I1"], ["orders#I1"], %w[orders#I1 orders#I2], []])
  end

  it "lets an example opt out of a guarded group" do
    examples = file(<<~SPEC).examples
      describe Order, guard: true do
        it("a") { expect(1).to eq(1) }
        it("b", guard: false) { expect(1).to eq(1) }
      end
    SPEC

    expect(examples.map(&:guarded?)).to eq([true, false])
  end

  it "rejects a tag that names no clause" do
    ["intent: true", 'guard: "orders"', 'guard: "orders#1"', "guard: names.first"].each do |tag|
      expect(file("it(\"a\", #{tag}) { x }").findings.map(&:code)).to eq(["tag/malformed"]), tag
    end
  end

  it "rejects a clause on a group" do
    expect(file('describe(Order, guard: "orders#I1") { it("a") { x } }').findings.map(&:code)).to eq(["tag/misplaced"])
  end

  # A regex reads all of these as tags.
  it "ignores the words anywhere but in an example's metadata" do
    source = <<~SPEC
      # it "a", guard: true do
      it "b" do
        create(:payment, intent: "pi_123")
        expect(source).to eq('it "c", guard: "orders#I1" do')
      end
    SPEC

    expect(file(source)).to have_attributes(tags: be_empty, findings: be_empty)
    expect(example(source)).not_to be_guarded
  end

  it "counts assertions, and not the word in a string or a name" do
    source = <<~SPEC
      it "expects an error", guard: true do
        expected = "expect"
        expect(a).to eq(expected); expect(b).to be_nil
        is_expected.to be_valid
        assert_equal 1, a
      end
    SPEC

    expect(example(source).assertions).to eq(4)
  end

  {
    "an `expect` with no matcher" => "expect(a)",
    "code after `next`" => "next\nexpect(a).to be(1)",
    "code under `if false`" => "if false\nexpect(a).to be(1)\nend",
    "code in a comment" => "# expect(a).to be(1)\na"
  }.each do |what, body|
    it("does not count #{what}") { expect(example("it(\"a\") {\n#{body}\n}").assertions).to eq(0) }
  end

  {
    "`if: false`" => 'it("a", if: false) { x }',
    "`unless: true`" => 'it("a", unless: true) { x }',
    "`if false` around it" => "if false\nit(\"a\") { x }\nend",
    "a `before` that skips" => 'describe("b") { before { skip }; it("a") { x } }'
  }.each do |what, source|
    it("takes an example with #{what} for skipped") { expect(example(source)).to be_skipped }
  end

  it "reads metadata in braces" do
    expect(example('it("a", { guard: true }) { x }')).to be_guarded
  end

  it "takes `it_behaves_like` for an example, named after its group" do
    expect(example('it_behaves_like "a payment"'))
      .to have_attributes(name: 'it behaves like "a payment"', assertions: 1, skipped?: false, unwritten?: false)
  end

  it "says so when the file is not valid Ruby" do
    expect(file("it(\"a\") {\n  expect(a.to be(1)\n}").findings).to match([have_attributes(code: "spec/invalid")])
  end

  it "reads any encoding" do
    source = "# encoding: iso-8859-1\nit(\"caf\xE9\", guard: true) { expect(1).to eq(1) }"

    expect(example(source).name).to eq("café")
    expect(example("\uFEFFit(\"a\", guard: true) { x }")).to be_guarded
  end

  it "does not take a conditional skip for a skipped example" do
    expect(example("it(\"a\", guard: true) { skip if ENV[\"CI\"]; expect(1).to eq(1) }")).not_to be_skipped
  end

  it "gives an example the same digest wherever it is nested" do
    flat = "it \"a\", guard: true do\n  expect(1).to eq(1)\nend\n"
    nested = "context \"b\" do\n#{flat.gsub(/^/, '  ')}end\n"

    expect(example(nested).digest).to eq(example(flat).digest)
  end
end

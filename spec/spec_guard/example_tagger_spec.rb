# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::ExampleTagger do
  let(:path) { "spec/models/order_spec.rb" }

  def tag(source, line, clause = nil)
    write path, source
    described_class.new(project).tag(path, line, clause && SpecGuard::Reference.parse!(clause))
    read(path)
  end

  before do
    capability "orders", <<~DOC
      ---
      intent:
        - id: I1
          clause: An old promise.
          superseded_by: [ I2 ]
        - id: I2
          clause: A promise.
        - id: I3
          clause: Another promise.
      ---
    DOC
  end

  it "guards an example from any line inside it" do
    source = "it \"a\", :js do\n  expect(1).to eq(1)\nend\n"

    expect(tag(source, 2)).to eq("it \"a\", :js, guard: true do\n  expect(1).to eq(1)\nend\n")
  end

  {
    'it("é", js: true) { x }' => 'it("é", js: true, guard: "orders#I2") { x }',
    "it { x }" => 'it(nil, guard: "orders#I2") { x }',
    'it "a", guard: true do; end' => 'it "a", guard: "orders#I2" do; end',
    'it "a", :guard do; end' => 'it "a", guard: "orders#I2" do; end',
    'it "a", :guard, :js do; end' => 'it "a", :js, guard: "orders#I2" do; end',
    'it("a", { js: true }) { x }' => 'it("a", { js: true, guard: "orders#I2" }) { x }',
    'it "a", intent: "orders#I3" do; end' => 'it "a", intent: %w[orders#I3 orders#I2] do; end',
    'it "a", intent: "orders#I1" do; end' => 'it "a", intent: "orders#I2" do; end'
  }.each do |before, after|
    it "turns `#{before}` into `#{after}`" do
      expect(tag(before, 1, "orders#I2")).to eq(after)
    end
  end

  it "guards a group, and refuses to prove a clause with one" do
    source = "describe Order do\n  it(\"a\") { x }\nend\n"

    expect(tag(source, 1)).to start_with("describe Order, guard: true do")
    expect { tag(source, 1, "orders#I2") }.to raise_error(SpecGuard::Error, /is a group/)
  end

  it "refuses a clause that is not active" do
    expect { tag('it("a") { x }', 1, "orders#I1") }.to raise_error(SpecGuard::Error, /not an active clause/)
  end

  it "refuses a line with no example, and an example already guarded" do
    expect { tag("# nothing\n", 1) }.to raise_error(SpecGuard::Error, /no example/)
    expect { tag('it("a", guard: true) { x }', 1) }.to raise_error(SpecGuard::Error, /already tagged/)
  end

  # RSpec reads the first argument as the description, so `it(guard: true)`
  # would run but `rspec --tag guard` would miss it.
  it "refuses a call that runs a shared group, which would get the tag as an argument" do
    expect { tag("it_behaves_like \"a payment\"\n", 1) }.to raise_error(SpecGuard::Error, /runs a shared group/)
  end

  it "refuses a file that the suite does not read" do
    write "spec/support/orders.rb", "it(\"a\") { x }"

    expect { described_class.new(project).tag("spec/support/orders.rb", 1) }
      .to raise_error(SpecGuard::Error, /is not one of the specs/)
  end

  it "writes metadata that RSpec itself selects on" do
    tag("RSpec.describe(Integer) do\n  subject { 1 }\n  it { is_expected.to eq(1) }\n  it(\"b\") { raise }\nend\n", 3)

    output, status = Open3.capture2e(RbConfig.ruby, "-S", "rspec", "--options", File::NULL, "--tag", "guard", path,
                                     chdir: app)
    expect(status).to be_success, output
    expect(output).to include("1 example, 0 failures")
  end

  describe "an example that already proves a clause" do
    before do
      capability "orders", <<~MARKDOWN
        ---
        capability: orders
        name: Orders
        status: built
        intent:
          - id: I1
            clause: One.
          - id: I2
            clause: Two.
          - id: I3
            clause: Three.
        ---
      MARKDOWN
      write "spec/a_spec.rb", 'RSpec.describe("A") { it("a", :js, guard: "orders#I1") { expect(1).to eq(1) } }'
    end

    it "keeps that clause" do
      expect(spec_guard("tag", "spec/a_spec.rb:1", "orders#I2").first).to eq(0)
      expect(read("spec/a_spec.rb")).to include("%w[orders#I1 orders#I2]")
    end

    it "moves to the other clause with --replace" do
      expect(spec_guard("tag", "spec/a_spec.rb:1", "orders#I2", "--replace", "orders#I1").first).to eq(0)
      expect(read("spec/a_spec.rb")).to include('it("a", :js, guard: "orders#I2")')
    end

    it "keeps the others with --replace, and says when it does not name the clause" do
      spec_guard("tag", "spec/a_spec.rb:1", "orders#I2")

      expect(spec_guard("tag", "spec/a_spec.rb:1", "orders#I3", "--replace", "orders#I2").first).to eq(0)
      expect(read("spec/a_spec.rb")).to include("%w[orders#I1 orders#I3]")
      expect(spec_guard("tag", "spec/a_spec.rb:1", "orders#I3", "--replace", "orders#I2"))
        .to match([2, "", /does not name orders#I2, but orders#I1, orders#I3/])
    end

    it "needs a clause with --replace" do
      expect(spec_guard("tag", "spec/a_spec.rb:1", "--replace", "orders#I1")).to match([2, "", /needs a clause/])
    end
  end

  %w[opts OPTIONS Shared::OPTIONS options.merge(js:true)].each do |argument|
    it "refuses an example whose last argument is `#{argument}`, which may be its options" do
      body = "RSpec.describe('A') { it('a', #{argument}) { expect(1).to eq(1) } }"
      write "spec/a_spec.rb", body

      expect(spec_guard("tag", "spec/a_spec.rb:1")).to match([2, "", /may hold the options/])
      expect(read("spec/a_spec.rb")).to eq(body)
    end
  end

  it "tags a group that is about a class" do
    write "spec/a_spec.rb", "RSpec.describe('A', Admin::Order) { it('a') { expect(1).to eq(1) } }"

    expect(spec_guard("tag", "spec/a_spec.rb:1").first).to eq(0)
  end
end

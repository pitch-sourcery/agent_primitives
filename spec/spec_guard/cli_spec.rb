# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::CLI do
  def run(*argv)
    out = StringIO.new
    err = StringIO.new
    [described_class.new(argv, out: out, err: err).run, out.string, err.string]
  end

  def stages(spec = <<~SPEC)
    RSpec.describe LongListPolicy do
      it "denies entry to a draft stage" do
        expect(policy).not_to permit_action(:accept_entry)
      end

      it "denies entry to an archived stage", intent: "project_stages#I3" do
        expect(policy).not_to permit_action(:accept_entry)
      end
    end
  SPEC
    capability "project_stages", <<~DOC
      ---
      status: built
      intent:
        - id: I3
          clause: Only a published stage accepts entries.
          evaluations:
            - spec/policies/long_list_policy_spec.rb
      ---
      # Project stages
    DOC
    write "spec/policies/long_list_policy_spec.rb", spec
  end

  describe "help and mistakes" do
    ["-h", "--help", "help"].each do |argument|
      it "prints the commands for #{argument}" do
        status, out, err = run(argument)

        expect(status).to eq(0)
        expect(out).to include("usage: spec_guard", *described_class::COMMANDS.keys)
        expect(err).to be_empty
      end
    end

    it "prints the options of one command" do
      status, out, = run("diff", "--help")

      expect(status).to eq(0)
      expect(out).to include("usage: spec_guard diff", "--base REF", "--strict")
    end

    it "prints the version" do
      expect(run("version")).to eq([0, "#{SpecGuard::VERSION}\n", ""])
    end

    {
      [] => "usage: spec_guard",
      ["chek"] => "unknown command: chek",
      ["check", "--base", "main"] => "invalid option: --base",
      %w[check extra] => "unexpected argument: extra",
      %w[add orders] => "missing argument: spec_guard add CAPABILITY TEXT",
      ["check", "--format", "xml"] => "invalid argument: --format xml",
      %w[tag spec/a_spec.rb] => "write FILE:LINE",
      %w[retire orders] => "is not a clause"
    }.each do |argv, message|
      it "exits 2 for `#{argv.join(' ')}`" do
        status, out, err = run(*argv)

        expect(status).to eq(2)
        expect(out).to be_empty
        expect(err).to include(message)
      end
    end
  end

  describe "check" do
    it "exits 0 when every clause is proven" do
      stages

      expect(spec_guard("check")).to eq([0, "1 capability, 1 clause — no offences\n", ""])
    end

    it "exits 1 and prints each offence" do
      stages "RSpec.describe(LongListPolicy) { it(\"a\") { x } }"
      status, out, = spec_guard("check")

      expect(status).to eq(1)
      expect(out).to include("docs/capabilities/project_stages.md\n  4:1   E  ", "[evaluation/untagged]", "1 offence")
    end

    it "prints JSON" do
      stages "RSpec.describe(LongListPolicy) { it(\"a\") { x } }"
      status, out, = spec_guard("check", "--format", "json")

      expect(status).to eq(1)
      expect(JSON.parse(out)).to include("errors" => 1, "findings" => [include("code" => "evaluation/untagged")])
    end

    it "says which guarded examples it does not cover" do
      stages
      write "spec/orders_spec.rb", 'it("a", guard: true) { expect(1).to eq(1) }'

      expect(spec_guard("check")[1]).to include("not checked here: 1 example with `guard: true`")
    end
  end

  describe "diff" do
    before do
      init_repository
      stages
      commit
    end

    def reword
      capability "project_stages", read("docs/capabilities/project_stages.md").sub("Only a published", "Any")
    end

    it "exits 0 when nothing got weaker" do
      status, out, = spec_guard("diff", "--strict")

      expect(status).to eq(0)
      expect(out).to include("no guarded spec got weaker")
    end

    it "prints the notices and still exits 0" do
      reword
      status, out, = spec_guard("diff")

      expect(status).to eq(0)
      expect(out).to include("[intent/rewritten]", "was:  Only a published stage", "now:  Any stage",
                             "1 notice to review")
    end

    it "exits 1 for a notice with --strict" do
      reword

      expect(spec_guard("diff", "--strict").first).to eq(1)
    end

    it "prints JSON" do
      reword

      expect(JSON.parse(spec_guard("diff", "--format", "json")[1])).to include("notices" => 1, "capabilities" => 1)
    end

    it "exits 2 when there is nothing to compare with" do
      status, _, err = spec_guard("diff", "--base", "no-such-ref")

      expect(status).to eq(2)
      expect(err).to include("cannot resolve")
    end
  end

  describe "proofs" do
    it "prints one line for each clause" do
      stages
      status, out, = spec_guard("proofs")

      expect(status).to eq(0)
      expect(out).to include("project_stages (built)",
                             "I3  Only a published stage accepts entries.    1 tagged example")
    end

    it "prints each example when it is given a scope, and leaves the untagged ones to JSON" do
      stages
      _, text, = spec_guard("proofs", "project_stages#I3")
      _, json, = spec_guard("proofs", "project_stages#I3", "--format", "json")

      expect(text).to include("spec/policies/long_list_policy_spec.rb — 1 tagged example",
                              "denies entry to an archived stage    1 assertion")
      expect(text).not_to include("draft stage")
      expect(JSON.parse(json).dig("proofs", 0, "files", 0, "untagged", 0))
        .to include("description" => "denies entry to a draft stage")
    end

    it "names a tag that sits on a group" do
      stages <<~SPEC
        RSpec.describe LongListPolicy, intent: "project_stages#I3" do
          it("denies entry to a draft stage") { expect(1).to eq(1) }
        end
      SPEC
      _, out, = spec_guard("proofs", "project_stages")

      expect(out).to include("0 tagged examples", "long_list_policy_spec.rb:1 sits on `describe`",
                             "1 tag in the suite cannot be used: 1 on a group rather than an example")
    end

    it "lists the examples that have no clause" do
      write "spec/orders_spec.rb", 'it("refuses", guard: true) { expect(1).to eq(1) }'
      _, out, = spec_guard("proofs")

      expect(out).to include("spec/orders_spec.rb — 1 guarded example", ":1  refuses    1 assertion")
    end
  end

  # From an empty app to a proven clause without opening a doc.
  it "writes, proves, changes and retires a clause from the command line" do
    init_repository
    write "spec/orders_spec.rb", "it \"refuses an overdraft\" do\n  expect(1).to eq(1)\nend\n"

    expect(spec_guard("add", "orders", "An order never exceeds the credit limit.").first).to eq(0)
    expect(spec_guard("check").first).to eq(1)
    expect(spec_guard("tag", "spec/orders_spec.rb:2", "orders#I1").first).to eq(0)
    expect(spec_guard("sync").first).to eq(0)
    expect(spec_guard("check").first).to eq(0)

    commit
    spec_guard("supersede", "orders#I1", "An order can exceed the limit once.", "--why", "Finance asked.")
    spec_guard("tag", "spec/orders_spec.rb:1", "orders#I2")
    expect(spec_guard("status", "orders", "built").first).to eq(0)
    expect(spec_guard("check").first).to eq(0)
    expect(spec_guard("diff")[1]).to include("[intent/deactivated]", "1 notice to review")
  end

  {
    "text that is not UTF-8" => [["add", "orders", "caf\xE9"], /not valid UTF-8/],
    "text that starts with a dash" => [["add", "orders", "-5 is refused"], /put `--` before/],
    "a path that starts with a tilde" => [["tag", "~nobody/a_spec.rb:1"], /does not exist/]
  }.each do |what, (arguments, message)|
    it("refuses #{what} without a backtrace") { expect(spec_guard(*arguments)).to match([2, "", message]) }
  end

  it "reads arguments as UTF-8 whatever the locale" do
    spec_guard("add", "orders", (+"A buyer pays in €.").force_encoding(Encoding::US_ASCII))

    expect(read("docs/capabilities/orders.md")).to include("clause: A buyer pays in €.")
  end
end

# frozen_string_literal: true

require "spec_helper"

# A shared group and the groups that run it depend on each other.
RSpec.describe SpecGuard::SharedUses do
  def reports(before, after, **)
    init_repository
    write "spec/t_spec.rb", before
    commit
    write "spec/t_spec.rb", after
    SpecGuard::Diff.new(project, **).call.findings.map { |finding| "#{finding.code}: #{finding.message}" }
  end

  changes = {
    "a changed `let`" => ["order.total", "1", "`let(:total)` changed"],
    "a changed hook" => ["{ pay }", "{ stub }", "`before` changed"],
    "a group that is no longer run" => [/^  include_.*\n/, "", "`before` is gone"],
    "a group from another file" =>
      [/(?=^  it)/, "  include_examples \"stubs\"\n", "`include_examples \"stubs\"` is new"]
  }

  %w[include_examples include_context].each do |run|
    context "with a guarded example next to `#{run}`" do
      let(:code) do
        <<~RUBY
          RSpec.shared_context("paid") do
            let(:total) { order.total }
            before { pay }
          end
          RSpec.describe "Order" do
            #{run} "paid"
            it("costs one", guard: true) { expect(total).to eq 1 }
          end
        RUBY
      end

      changes.each do |what, (from, to, message)|
        it "reports #{what}" do
          expect(reports(code, code.sub(from, to))).to include(a_string_including(message))
        end
      end

      it "reports a hook that can now skip, for the whole suite too" do
        plain = code.sub(", guard: true", "")

        expect(reports(plain, plain.sub("{ pay }", "{ pay; skip if ENV['CI'] }"), all: true))
          .to match([a_string_starting_with("setup/weakened: `before` can now skip")])
      end

      it "says nothing about a group of examples that is run as well" do
        more = "RSpec.shared_examples('more') { it('is open') { expect(order).to be_open } }\n#{code}"

        expect(reports(more, more.sub(/(?=^  it\("costs)/, "  include_examples 'more'\n"))).to be_empty
      end
    end
  end

  context "with a guarded example in a shared group" do
    let(:code) do
      <<~RUBY
        RSpec.describe "Order" do
          shared_examples("priced") { it("costs one", guard: true) { expect(price).to eq 1 } }
          shared_examples("sold") { include_examples "priced" }
          context("member") { let(:price) { member.price }; let(:other) { 1 }; it_behaves_like "priced" }
          context("guest") { let(:price) { guest.price }; it_behaves_like "sold" }
        end
      RUBY
    end

    {
      "a `let` that it uses, where the group is run" => ["member.price", "1"],
      "the same, through another shared group" => ["guest.price", "1"],
      "a new hook there" => ['context("member") { ', 'context("member") { before { stub }; '],
      "a use that is now skipped" => ['context("member")', 'xcontext("member")'],
      "a use that is gone" => [/^  context\("member"\).*\n/, ""]
    }.each do |what, (from, to)|
      it "reports #{what}" do
        expect(reports(code, code.sub(from, to))).to match([/setup.changed: the use of “priced” (?:changed|is gone)/])
      end
    end

    {
      "a `let` there that it does not use" => ["{ 1 }", "{ 2 }"],
      "one more use" => [/(?=^end)/, "  context(\"staff\") { let(:price) { 1 }; it_behaves_like \"priced\" }\n"]
    }.each do |what, (from, to)|
      it("says nothing about #{what}") { expect(reports(code, code.sub(from, to))).to be_empty }
    end
  end
end

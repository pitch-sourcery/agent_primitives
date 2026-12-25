# frozen_string_literal: true

require "spec_helper"

# Each example edits one spec file and compares it with the commit before.
RSpec.describe SpecGuard::Diff::Setups do
  let(:source) { <<~'SPEC' }
    LIMIT = 100
    class FakeBank; def charge(sum) = sum.positive?; end

    RSpec.describe Order do
      let(:account) { build(:account, limit: LIMIT) }
      let(:unused) { 1 }
      let!(:audit) { create(:audit) }
      subject(:order) { build(:order, account: account) }
      before { sign_in(account) }

      def refuse(order)
        expect(order).to be_refused
        expect(order.errors).to be_any
      end

      it "is refused", guard: true do
        order.submit(FakeBank.new)
        refuse(order)
      end

      %w[card cash].each do |kind|
        it("takes #{kind}", guard: true) { expect(pay(kind)).to be(true) }
      end

      context "when closed" do
        let(:account) { build(:account, :closed) }

        it("is invalid", guard: true) { is_expected.not_to be_valid }
      end
    end
  SPEC

  # Yields the source to a change, and returns the codes and messages.
  def changed(all: false)
    init_repository
    write "spec/order_spec.rb", source
    commit
    edited = yield(source)
    raise "the change did nothing" if edited == source

    write "spec/order_spec.rb", edited
    SpecGuard::Diff.new(project, all: all).call.findings.map { |finding| [finding.code, finding.message] }
  end

  def replaced(from, to, **) = changed(**) { |text| text.sub(from, to) }

  it "reports a changed `let` once, with the number of examples that depend on it" do
    expect(replaced("build(:account, limit", "create(:account, limit"))
      .to eq([["setup/changed", "`let(:account)` changed: 2 guarded examples depend on it"]])
  end

  it "points at the definition" do
    init_repository
    write "spec/order_spec.rb", source
    commit
    write "spec/order_spec.rb", source.sub("sign_in(", "sign_out(")

    expect(SpecGuard::Diff.new(project).call.findings.map(&:line)).to eq([9])
  end

  {
    "a constant" => ["= 100", "= 9", "`LIMIT` changed"],
    "a class" => ["sum.positive?", "true", "the method `charge` changed"],
    "the subject" => ["build(:order,", "build(:invoice,", "`subject(:order)` changed"],
    "an eager `let!` that nothing names" => ["create(:audit)", "nil", "`let!(:audit)` changed"],
    "a hook" => ["{ sign_in(account) }", "{ sign_out }", "`before` changed"],
    "a new hook" => ["  let(:unused)", "  after { sign_out }\n  let(:unused)", "`after` is new"],
    "a hook that is gone" => ["  before { sign_in(account) }\n", "", "`before` is gone"],
    "a helper method" => ["be_refused", "be_late", "the method `refuse` changed"],
    "other cases in a loop" => ["%w[card cash]", "%w[card check]", "the `each` around it changed"]
  }.each do |what, (from, to, message)|
    it "reports #{what}" do
      message = message.sub("let!", "let")
      expect(replaced(from, to)).to match([["setup/changed", /\A#{Regexp.escape(message)}: \d guarded example/]])
    end

    it "leaves #{what} to the guarded examples" do
      expect(changed(all: true) { |text| text.sub(from, to) }.map(&:first)).to eq(["setup/changed"])
      write "spec/order_spec.rb", source.gsub(", guard: true", "")
      commit
      write "spec/order_spec.rb", source.gsub(", guard: true", "").sub(from, to)

      expect(SpecGuard::Diff.new(project, all: true).call).to be_clean
    end
  end

  {
    "a definition that nothing uses" => ["let(:unused) { 1 }", "let(:unused) { 2 }"],
    "a new definition that nothing uses" => ["  let(:unused)", "  def zero = 0\n  let(:unused)"],
    "a comment in a hook" => ["{ sign_in(account) }", "do\n    # as the owner\n    sign_in(account)\n  end"],
    "another way to write a `let`" => ["let(:account)", "let_it_be(:account)"]
  }.each do |what, (from, to)|
    it("says nothing about #{what}") { expect(replaced(from, to)).to be_empty }
  end

  it "does not blame an outer `let` that an inner one hides" do
    expect(replaced(":closed",
                    ":shut")).to eq([["setup/changed", "`let(:account)` changed: 1 guarded example depends on it"]])
  end

  it "reports assertions that a helper lost, for the whole suite too" do
    lost = "    expect(order.errors).to be_any\n"

    expect(replaced(lost, "", all: true))
      .to eq([["setup/weakened", "the method `refuse` lost 1 assertion: 1 example depends on it"]])
  end

  it "reports a case that a loop lost, for the whole suite too" do
    expect(replaced("%w[card cash]", "%w[card]", all: true))
      .to eq([["setup/weakened", "the `each` around it lost 1 case: 1 example depends on it"]])
  end

  it "takes assertions that moved into a helper for a change, not a loss" do
    codes = changed do |text|
      text.sub("{ expect(pay(kind)).to be(true) }", "{ pays(kind) }")
          .sub("  def refuse", "  def pays(kind) = expect(pay(kind)).to(be(true))\n\n  def refuse")
    end.map(&:first)

    expect(codes).to eq(["proof/changed"])
  end

  it "reports every example under a `before` that skips" do
    codes = replaced("before { sign_in(account) }", "before { skip }", all: true).map(&:first)

    expect(codes.tally).to include("proof/skipped" => 3)
  end

  it "follows a shared group, and a method that defines examples, in the same file" do
    init_repository
    body = <<~'SPEC'
      RSpec.describe Order do
        shared_context("signed in") { let(:user) { build(:user) } }
        include_context "signed in"
        def self.refuses(kind) = it("refuses #{kind}", guard: true) { expect(user.pay(kind)).to be(false) }
        refuses :card
        refuses :cash
      end
    SPEC
    write "spec/order_spec.rb", body
    commit

    write "spec/order_spec.rb", body.sub("build(:user)", "nil").sub("  refuses :cash\n", "")
    expect(SpecGuard::Diff.new(project).call.findings.map(&:message))
      .to eq(["`let(:user)` changed: 1 guarded example depends on it",
              "the use of `refuses` lost 1 case: 1 example depends on it"])
  end

  {
    "a name that is a variable" => "public_send(role)",
    "a name that is put together" => "send(\"\#{role}_user\")",
    "`method`" => "method(role).call"
  }.each do |what, call|
    it "follows a `let` that is called through #{what}" do
      init_repository
      body = <<~SPEC
        RSpec.describe "Orders" do
          let(:admin) { 200 }
          let(:admin_user) { 200 }
          let(:other) { 1 }
          %i[admin].each { |role| it("lets \#{role} in", guard: true) { expect(#{call}).to eq 200 } }
        end
      SPEC
      write "spec/order_spec.rb", body
      commit
      write "spec/order_spec.rb", body.gsub("{ 200 }", "{ 1 }")

      expect(SpecGuard::Diff.new(project).call.findings.map(&:message)).to include(/`let\(:admin\w*\)` changed/)
    end
  end
end

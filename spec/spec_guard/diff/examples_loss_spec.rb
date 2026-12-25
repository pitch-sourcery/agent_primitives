# frozen_string_literal: true

require "spec_helper"

# Ways to make a failing example go away. Each pair was run with RSpec first: the
# example ran before the change, and after it no longer runs or can no longer fail.
RSpec.describe SpecGuard::Diff::Examples do
  def group(body, opening: 'RSpec.describe "T" do') = "#{opening}\n#{body.gsub(/^/, '  ').chomp}\nend\n"

  def codes(before, after, **)
    init_repository
    write "spec/t_spec.rb", before
    commit
    write "spec/t_spec.rb", after
    SpecGuard::Diff.new(project, **).call.findings.map(&:code)
  end

  test = 'it("a") { expect(1).to eq 2 }'
  shared = "shared_examples(\"s\") { #{test} }"

  # What to add to or change in a file, and what that is reported as.
  {
    "a skip, next to an example that skips" =>
      ["#{test}\nit(\"b\") { skip \"later\" }", "x#{test}\nit(\"b\") { skip \"later\" }", "proof/skipped"],
    "an empty body, when a helper held the assertion" =>
      ["def chk = expect(1).to(eq(2))\nit(\"a\") { chk }", "def chk = expect(1).to(eq(2))\nit(\"a\") { }",
       "proof/weakened"],
    "one of two calls of an asserting helper" =>
      ["def chk(n) = expect(n).to(eq(1))\nit(\"a\") { chk 1; chk 2 }",
       "def chk(n) = expect(n).to(eq(1))\nit(\"a\") { chk 1 }", "proof/weakened"],
    "a skip on a condition" => [test, test.sub("{ ", "{ skip if ENV[\"CI\"]; "), "proof/skipped"],
    "a skip in brackets" => [test, test.sub("{ ", "{ (skip); "), "proof/skipped"],
    "a skip and return" => [test, test.sub("{ ", "{ skip and return; "), "proof/skipped"],
    "a skip in a hook on a condition" => [test, "before { skip if ENV[\"CI\"] }\n#{test}", "setup/weakened"],
    "a skip in a helper" => ["def go = nil\n#{test.sub('{ ', '{ go; ')}", "def go = skip\n#{test.sub('{ ', '{ go; ')}",
                             "proof/skipped"],
    "computed metadata" => [test, test.sub('"a"', '"a", skip: !ENV["X"]'), "proof/skipped"],
    "a loop with nothing in it" => ["[1].each { #{test} }", "[].each_with_index { #{test} }", "proof/skipped"],
    "a loop that runs 0 times" => ["2.times { #{test} }", "0.times { #{test} }", "proof/skipped"],
    "a case taken out of a list" => ["[1, 2].each { |z| #{test} }", "[1].each { |z| #{test} }", "setup/weakened"],
    "a case taken out of a constant" =>
      ["ALL = [1, 2].freeze\nALL.each { |z| #{test} }", "ALL = [1].freeze\nALL.each { |z| #{test} }", "setup/weakened"],
    "the branch that never runs" => [test, "if true\n  1\nelse\n  #{test}\nend", "proof/skipped"],
    "an `around` that never runs its example" => [test, "around { |example| }\n#{test}", "proof/skipped"],
    "a hook that no longer applies" =>
      ["before { expect(1).to eq 2 }\n#{test}", "before(:each, :slow) { expect(1).to eq 2 }\n#{test}",
       "setup/weakened"],
    "a shared group that nothing includes" => [test, shared, "proof/unused"],
    "another example with the focus" => ["#{test}\nit(\"b\") { }", "#{test}\nfit(\"b\") { }", "spec/focused"],
    "another group with the focus" =>
      ["#{test}\ndescribe(\"b\") { }", "#{test}\ndescribe(\"b\", :focus) { }", "spec/focused"],
    "a case left out of a loop" => ["[1, 2].each { |z| #{test} }", "[1, 2].first(1).each { |z| #{test} }",
                                    "setup/weakened"],
    "a case taken out of a list with another" =>
      ["([1, 2] + [3]).each { |z| #{test} }", "([1] + [3]).each { |z| #{test} }", "setup/weakened"],
    "a skip in each branch" =>
      [test, test.sub("{ ", "{ if ENV[\"CI\"] then skip(1) else skip(2) end; "), "proof/skipped"],
    "a condition around it" => [test, "#{test} if ENV[\"X\"]", "setup/weakened"],
    "a condition that is never met" => [test, "false and #{test}", "proof/skipped"],
    "a method that nothing calls" => [test, "def self.later\n  #{test}\nend", "proof/skipped"],
    "a constant list with nothing in it" => ["ALL = [1].freeze\nALL.each { |z| #{test} }",
                                             "ALL = [].freeze\nALL.each { |z| #{test} }", "proof/skipped"],
    "a skip after it" => [test, "after { skip }\n#{test}", "proof/skipped"],
    "a `next` for one case" => ["[1, 2].each { |z| #{test} }",
                                "[1, 2].each do |z|\n  next if z == 2\n  #{test}\nend", "setup/weakened"],
    "a `next` in an `and`" => ["[1, 2].each { |z| #{test} }",
                               "[1, 2].each do |z|\n  z == 2 and next\n  #{test}\nend", "setup/weakened"],
    "a case taken out of a local variable" =>
      ["all = [1, 2]\nall.each.with_index { |z| #{test} }", "all = [1]\nall.each.with_index { |z| #{test} }",
       "setup/weakened"],
    "a call of a method that defines it" =>
      ["def self.adds = #{test}\nadds\nadds", "def self.adds = #{test}\nadds", "setup/weakened"],
    "a hook that skips, on a condition" => [test, "before { skip } if ENV[\"X\"]\n#{test}", "setup/weakened"],
    "a filtered hook that skips" => [test, "before(:each, :slow) { skip }\n#{test}", "setup/weakened"],
    "an `around` that runs it on a condition" =>
      [test, "around { |example| example.run if ENV[\"X\"] }\n#{test}", "setup/weakened"],
    "an `around` that only looks at it" => [test, "around { |example| example.id }\n#{test}", "proof/skipped"],
    "one more skip on a condition" => [test.sub("{ ", "{ skip if ENV[\"X\"]; "),
                                       test.sub("{ ", "{ skip if ENV[\"X\"]; skip if ENV[\"Y\"]; "), "proof/skipped"],
    "a call of an asserting helper in a module" =>
      ["module Helps\n  def chk = expect(1).to(eq(2))\nend\ninclude Helps\nit(\"a\") { chk }",
       "module Helps\n  def chk = expect(1).to(eq(2))\nend\ninclude Helps\nit(\"a\") { 1 }", "proof/weakened"],
    "a bare `next` before it" => [test, "next\n#{test}", "proof/removed"]
  }.each do |what, (before, after, code)|
    it "reports #{what}, tagged or not" do
      expect(codes(group(before), group(after), all: true)).to eq([code])
      guarded = [before, after].map { |body| group(body.gsub('it("a"', 'it("a", guard: true')) }
      expect(codes(*guarded)).not_to be_empty
    end
  end

  # An edit that only a guarded example reports.
  {
    "the shared group left out" => ["#{shared}\ninclude_examples \"s\"", shared],
    "other arguments for the shared group" => ["#{shared}\ninclude_examples \"s\", 2",
                                               "#{shared}\ninclude_examples \"s\", 1"],
    "a private method" => ["private def v = 1\nit(\"a\") { expect(v).to eq 2 }",
                           "private def v = 2\nit(\"a\") { expect(v).to eq 2 }"],
    "a method of the file that begins with `it_`" =>
      ["def self.it_uses(n) = let(:v) { n }\nit_uses 1\nit(\"a\") { expect(v).to eq 2 }",
       "def self.it_uses(n) = let(:v) { n }\nit_uses 2\nit(\"a\") { expect(v).to eq 2 }"],
    "a matcher" => ["matcher(:be_ok) { match { false } }\nit(\"a\") { expect(1).to be_ok }",
                    "matcher(:be_ok) { match { true } }\nit(\"a\") { expect(1).to be_ok }"],
    "a matcher with another name" =>
      ["matcher(:be_ok) { match { false } }\nalias_matcher :be_good, :be_ok\nit(\"a\") { expect(1).to be_good }",
       "matcher(:be_ok) { match { true } }\nalias_matcher :be_good, :be_ok\nit(\"a\") { expect(1).to be_good }"],
    "a method from `define_method`" => ["define_method(:v) { 1 }\nit(\"a\") { expect(v).to eq 2 }",
                                        "define_method(:v) { 2 }\nit(\"a\") { expect(v).to eq 2 }"],
    "a method called by name" => ["def v = 1\nit(\"a\") { expect(send(:v)).to eq 2 }",
                                  "def v = 2\nit(\"a\") { expect(send(:v)).to eq 2 }"],
    "an included module" => ["include Slow\n#{test}", "include Fast\n#{test}"],
    "a `let` on `self`" => ["self.let(:v) { 1 }\nit(\"a\") { expect(v).to eq 2 }",
                            "self.let(:v) { 2 }\nit(\"a\") { expect(v).to eq 2 }"],
    "a default" => ["V ||= 1\n#{test}", "V ||= 2\n#{test}"],
    "a `next` on a condition" => ["[1, 2].each { |z| #{test} }",
                                  "[1, 2].each do |z|\n  next if z == 2\n  #{test}\nend"],
    "a `case`" => ["case ENV[\"X\"]\nwhen nil then #{test}\nend", "case ENV[\"X\"]\nwhen \"y\" then #{test}\nend"],
    "another branch of a `case`" =>
      ["case ENV[\"X\"]\nwhen nil then #{test}\nwhen 1 then 2\nend",
       "case ENV[\"X\"]\nwhen nil then 2\nwhen 1 then #{test}\nend"],
    "an `and`" => [test, "ENV[\"X\"] and #{test}"],
    "a `while`" => [test, "#{test} while false"]
  }.each do |what, (before, after)|
    it "reports #{what} for a guarded example" do
      before, after = [before, after].map { |body| group(body.gsub('it("a"', 'it("a", guard: true')) }

      expect(codes(before, after)).not_to be_empty
    end
  end

  it "reports another class or other metadata on the group of a guarded example" do
    body = 'it("a", guard: true) { expect(described_class).to be_ok }'
    from = group(body, opening: "RSpec.describe Order do")

    expect(codes(from, group(body, opening: "RSpec.describe Invoice do"))).to eq(["setup/changed"])
    expect(codes(from, group(body, opening: 'RSpec.describe Order, if: ENV["X"] do'))).to eq(["setup/weakened"])
  end

  it "covers an example whose clause is not written anywhere" do
    from = 'it("a", guard: "orders#I1") { expect(1).to eq 1 }'

    expect(codes(group("#{from}\nit(\"b\") { 1 }"), group('it("b") { 1 }'))).to eq(["proof/removed"])
  end

  {
    "a skip in a neighbour" => ["#{test}\nit(\"b\") { expect(1).to eq 1 }",
                                "#{test}\nit(\"b\") { skip; expect(1).to eq 1 }"],
    "a planned neighbour" => [test, "pending \"to do\"\n#{test}\nit \"to do as well\""],
    "a new example and a new context" => [test, "#{test}\ncontext(\"c\") { it(\"b\") { expect(1).to eq 1 } }"],
    "a `require`" => [test, "require \"set\"\n#{test}"],
    "another call of a method that defines examples" =>
      ["def self.adds(n) = it(\"adds\") { n }\nadds 1\n#{test}",
       "def self.adds(n) = it(\"adds\") { n }\nadds 1\nadds 2\n#{test}"]
  }.each do |what, (before, after)|
    it "says nothing about a guarded example for #{what}" do
      expect(codes(*[before, after].map { |body| group(body.gsub('it("a"', 'it("a", guard: true')) })).to be_empty
    end
  end

  block = "{ |z| #{test} }"
  {
    "a list under a name" => ["[1, 2].each #{block}", "all = [1, 2].freeze\nall.each #{block}"],
    "a range" => ["[1, 2].each #{block}", "(1..2).each #{block}"],
    "a list that is not known" => ["[1, 2].each #{block}", "All::ROWS.each #{block}"],
    "one loop split in two" => ["[1, 2].each #{block}", "[1].each #{block}\n[2].each #{block}"],
    "two calls put in a loop" => ["def self.adds(z) = #{test}\nadds 1\nadds 2",
                                  "def self.adds(z) = #{test}\n[1, 2].each { |z| adds z }"],
    "a shorter list that only a hook uses" => ["ALL = [1, 2]\nbefore { ALL }\n#{test}",
                                               "ALL = [1]\nbefore { ALL }\n#{test}"],
    "a `let` with the name `skip`" => ["let(:skip) { 1 }\nbefore { page(1) }\n#{test}",
                                       "let(:skip) { 1 }\nbefore { page(skip) }\n#{test}"],
    "a skip moved to a helper" => [test.sub("{ ", "{ skip if ENV[\"X\"]; "),
                                   "def on_x = (skip if ENV[\"X\"])\n#{test.sub('{ ', '{ on_x; ')}"],
    "an assertion that nothing in a module used" =>
      ["module Helps\n  def chk = expect(1).to(eq(2))\nend\ninclude Helps\n#{test}", "include Helps\n#{test}"]
  }.each do |what, (before, after)|
    it "says nothing with `--all` for #{what}" do
      expect(codes(group(before), group(after), all: true)).to be_empty
    end
  end

  it "reports a condition around many examples once" do
    many = %w[a b].map { |name| "it(\"#{name}\") { expect(1).to eq 2 }" }.join("\n")

    expect(codes(group(many), group("if ENV[\"X\"]\n#{many}\nend"), all: true)).to eq(["setup/weakened"])
  end

  it "reports what is gone where it was" do
    init_repository
    write "spec/a_spec.rb", group("let(:x) { 1 }\n\nbefore { expect(1).to eq 1 }\nit(\"a\") { expect(2).to eq 2 }")
    commit
    delete "spec/a_spec.rb"
    write "spec/b_spec.rb", group('it("a") { expect(2).to eq 2 }')

    expect(SpecGuard::Diff.new(project, all: true).call.findings.map { |finding| [finding.path, finding.line] })
      .to eq([["spec/a_spec.rb", 4]])
  end
end

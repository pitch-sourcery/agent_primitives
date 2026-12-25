# frozen_string_literal: true

require "spec_helper"

RSpec.describe SpecGuard::Source do
  def text(code)
    source = described_class.new(code)
    source.text(source.root.statements)
  end

  {
    "comments" => ["a(1) # one\n# two\nb", "a(1)\nb"],
    "embedded documents" => ["a\n=begin\nx\n=end\nb", "a\nb"],
    "line breaks" => ["a(1,\n  2)\n  .b", "a(1, 2).b"],
    "Windows line endings" => ["a <<~X\r\n  one\r\nX\r\nb\r\n", "a <<~X\n  one\nX\nb\n"],
    "semicolons" => ["a; b;", "a\nb"],
    "the spaces in a word list" => ["%w[a  b\n c]", "%w[a b c]"]
  }.each do |what, (one, other)|
    it("ignores #{what}") { expect(text(one)).to eq(text(other)) }
  end

  {
    "the spaces in a string" => ['a("b  c")', 'a("b c")'],
    "what a heredoc says" => ["a <<~X\n  one\nX\n", "a <<~X\n  two\nX\n"],
    "where a statement ends" => ["a\n-b", "a - b"],
    "two arguments made one" => ["a b, -1", "a b -1"]
  }.each do |what, (one, other)|
    it("sees #{what}") { expect(text(one)).not_to eq(text(other)) }
  end

  it "reads what comes after a heredoc on its line" do
    one = described_class.new("a(<<~X) { b }\n  one\nX\n")
    other = described_class.new("a(<<~X) { c }\n  one\nX\n")

    expect([one, other].map { |source| source.inside(source.root.statements.body.first.block) }.uniq.size).to eq(2)
  end
end

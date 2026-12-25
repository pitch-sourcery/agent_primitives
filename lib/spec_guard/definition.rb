# frozen_string_literal: true

require "prism"
require_relative "assertion_counter"
require_relative "certain"

module SpecGuard
  # Something in a spec file that an example can depend on: a `let`, a `before`, a
  # helper method, a constant, or a loop or condition around it.
  class Definition
    attr_reader :label, :names, :cases

    # `parts` are the nodes that make it what it is, and `body` the code that runs
    # as part of an example.
    #
    # - `always`: it affects every example in its group, used by name or not.
    # - `idle`: its body may not run at all.
    # - `runs`: whether it lets the examples run, or nil when a condition decides.
    # - `cases`: how often it runs them, or nil when that is not known.
    # - `growth`: another one of it loses nothing.
    # - `apart`: it is in a class, where `skip` is not the one of RSpec.
    # - `inner`: the definitions that are part of it.
    def initialize(source:, label:, node:, parts:, names: [], always: false, body: nil, idle: false, runs: true,
                   cases: 1, growth: false, apart: false, inner: [])
      @source = source
      @label = label
      @node = node
      @parts = parts.compact
      @names = names
      @always = always
      @body = body
      @idle = idle
      @runs = runs
      @cases = cases
      @growth = growth
      @apart = apart
      @inner = inner
    end

    def always? = @always

    def growth? = @growth

    def never? = @runs == false

    def conditional? = @runs.nil?

    def method? = @node.is_a?(Prism::DefNode)

    # A `let` or `subject`, which an inner group can replace.
    def value? = @names.any? && @node.is_a?(Prism::CallNode)

    def line = @node.location.start_line

    def column = @node.location.start_column + 1

    def text = @text ||= [*@parts.map { |part| text_of(part) }, cases, *@inner.map(&:text)].join("\n")

    def assertions = @assertions ||= @idle ? 0 : @parts.sum { |part| AssertionCounter.count(part) }

    # What it depends on in turn.
    def uses = @uses ||= Names.in(@parts).uniq

    # What its body uses each time it runs.
    def certain = @certain ||= @idle || @apart ? [] : Certain.in([@body])

    # The `skip` and `pending` in its body.
    def skips = @skips ||= @apart ? [] : Names.in([@body]) & Names::STOPS

    private

    def text_of(part) = part.is_a?(Prism::BlockNode) ? @source.inside(part) : @source.text(part)
  end
end

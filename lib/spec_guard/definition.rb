# frozen_string_literal: true

require "prism"
require_relative "names"
require_relative "reach"

module SpecGuard
  # Something in a spec file that an example can depend on: a `let`, a `before`, a
  # helper method, a constant, or a loop or condition around it.
  class Definition
    attr_reader :label, :names, :cases

    # `parts` are the nodes that make it what it is. `always` means that it affects
    # every example in its group, used by name or not. `body` is the code that runs
    # as part of an example. `idle` means that this code may not run at all, and
    # `never` that the examples do not. `conditional` leaves that to a condition.
    # `cases` is how often they run.
    def initialize(source:, label:, node:, parts:, names: [], always: false, body: nil, idle: false, never: false,
                   conditional: false, cases: nil)
      @source = source
      @label = label
      @node = node
      @parts = parts.compact
      @names = names
      @always = always
      @body = body
      @idle = idle
      @never = never
      @conditional = conditional
      @cases = cases
    end

    def always? = @always

    def never? = @never

    def conditional? = @conditional

    def method? = @node.is_a?(Prism::DefNode) && !always?

    def line = @node.location.start_line

    def column = @node.location.start_column + 1

    def text
      @text ||= @parts.map do |part|
        part.is_a?(Prism::BlockNode) ? @source.inside(part) : @source.text(part)
      end.join("\n")
    end

    def assertions = @assertions ||= @idle ? 0 : @parts.sum { |part| AssertionCounter.count(part) }

    # What it depends on in turn.
    def uses = @uses ||= Names.in(@parts).uniq

    # The `skip` or `pending` that it always reaches, or nil.
    def skip = @idle ? nil : Reach.skip_in(@body)

    # Whether it can skip an example, always or on a condition.
    def skips? = !@body.nil? && !@idle && Names.in([@body]).intersect?(Reach::SKIPS)
  end
end

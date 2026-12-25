# frozen_string_literal: true

require "digest"
require_relative "assertion_counter"
require_relative "setup"

module SpecGuard
  # One example in a spec file, with what is needed to tell whether it changed.
  # Reading its code is left until something asks, because most never do.
  class Example
    attr_reader :path, :references

    # `groups` are the groups around the call, outermost first.
    def initialize(path:, source:, call:, groups:, references:, setup:)
      @path = path
      @source = source
      @call = call
      @groups = groups
      @references = references.uniq
      @setup = setup
      @setting = [call, *groups.reverse].map(&:guard).find { |guard| !guard.nil? }
    end

    def line = @call.line

    def name = @call.description

    def title = name || "(no description)"

    def guarded? = references.any? || @setting == true

    # The descriptions of the groups around it.
    def place = @place ||= @groups.map(&:description)

    # Where it is, for an example with no name to know it by.
    def nameless_place = name.nil? ? place : nil

    # Left out with `guard: false`.
    def exempt? = references.empty? && @setting == false

    # Guarded on its own account, with no written clause.
    def standalone? = guarded? && references.empty?

    # The names of the shared groups around it. One with metadata can be included
    # by that alone, so it is left out.
    def shared_groups
      @groups.select { |group| group.shared? && group.plain? }.map(&:description)
    end

    def unwritten? = @call.unwritten?

    def skipped?
      calls.any?(&:skipped?) || setup.any?(&:never?) || cases.zero? ||
        [own_skip, *setup.map(&:skip)].compact.any? { |name| !@setup.defines?(name) }
    end

    # Whether a condition in its own code, or around it, can skip it.
    def skippable?
      [*calls, *setup].any?(&:conditional?) || (uses & Reach::SKIPS).any? { |name| !@setup.defines?(name) }
    end

    # How often it runs, as far as its file tells.
    def cases = @setup.cases

    # Whether it runs the shared group with this name.
    def includes?(group)
      @call.inclusion? && Inclusion.of?(@call.node, group) && !place.include?(group) && !skipped?
    end

    # Its own, and those in the setup it uses. The first one in a method it calls
    # is counted as its own.
    def assertions = own_assertions + setup.sum(&:assertions) - helpers.size

    # Each call of a method that asserts counts as one.
    def own_assertions
      @own_assertions ||= AssertionCounter.count(@call.block) + uses.count { |name| helpers.include?(name) } +
                          (@call.inclusion? ? 1 : 0)
    end

    # Changes when what the example does changes. Its tags do not count.
    def digest
      @digest ||= Digest::SHA256.hexdigest([*@call.untagged_arguments.map { |node| @source.text(node) },
                                            body].join("\n"))
    end

    # The same without the description.
    def body = @body ||= Digest::SHA256.hexdigest(@call.block ? @source.inside(@call.block) : "")

    # The definitions in the file that it depends on.
    def setup = @setup.definitions

    private

    # The example and the groups around it.
    def calls = [@call, *@groups]

    # The names in its own code.
    def uses = @uses ||= Names.in([@call.block])

    # The methods it calls that assert something.
    def helpers
      @helpers ||= uses & setup.select { |found| found.method? && found.assertions.positive? }.flat_map(&:names)
    end

    def own_skip = @call.inclusion? ? nil : Reach.skip_in(@call.block)
  end
end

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
    def shared_groups = @groups.select { |group| group.shared? && group.plain? }.map(&:description)

    def unwritten? = @call.unwritten?

    def skipped?
      return @skipped if defined?(@skipped)

      @skipped = calls.any?(&:skipped?) || @setup.skips?(@call.inclusion? ? [] : Certain.in([@call.body]))
    end

    # The conditions in its own code that can skip it.
    def own_skips = uses.count { |name| @setup.skip?(name) } + (@call.conditional? ? 1 : 0)

    # The same, with those in what it depends on.
    def skips = own_skips + setup.count { |definition| skippable?(definition) }

    def skippable?(definition) = @setup.skippable?(definition)

    # How often it runs, or nil when that is not known.
    def cases = @setup.cases

    # Whether it stands for the examples of a shared group, at this call.
    def inclusion?(node) = @call.inclusion? && @call.node.equal?(node)

    # Its own, and those in the setup it uses. The first one in a method it calls
    # is counted as its own.
    def assertions = own_assertions + @setup.assertions - helpers.map { |name| name.delete_prefix(".") }.uniq.size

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
  end
end

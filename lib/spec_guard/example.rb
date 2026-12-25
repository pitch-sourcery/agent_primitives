# frozen_string_literal: true

require "digest"
require_relative "assertion_counter"
require_relative "setup"

module SpecGuard
  # One example in a spec file, with what is needed to tell whether it changed.
  # Reading its code is left until something asks, because most never do.
  class Example
    attr_reader :path, :references

    # `groups` are the groups around the call, outermost first. `uses` finds what
    # runs the shared group around it.
    def initialize(path:, source:, call:, groups:, references:, setup:, uses:)
      @path = path
      @source = source
      @call = call
      @groups = groups
      @references = references.uniq
      @scoped = setup
      @shared_uses = uses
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

    # The nearest one.
    def shared_group = shared_groups.last

    # The scopes around it, innermost first.
    def scopes = @scoped.scopes

    # Those that are part of the nearest shared group.
    def shared_scopes = @shared_scopes ||= scopes.take(1 + scopes.index { |scope| scope.shared?(shared_group) })

    def node = @call.node

    def unwritten? = @call.unwritten?

    def skipped?
      return @skipped if defined?(@skipped)

      @skipped = left_out? || @scoped.skips?(@call.inclusion? ? [] : Certain.in([@call.body]))
    end

    # The conditions in its own code that can skip it.
    def own_skips = uses.count { |name| @scoped.skip?(name) } + (@call.conditional? ? 1 : 0)

    # The same, with those in what it depends on.
    def skips = own_skips + setup.count { |definition| skippable?(definition) }

    def skippable?(definition) = @scoped.skippable?(definition)

    # How often it runs, or nil when that is not known.
    def cases = @scoped.cases

    # Whether it stands for the examples of a shared group.
    def inclusion? = @call.inclusion?

    # Its own, and those in the setup it uses. The first one in a method it calls
    # is counted as its own.
    def assertions = own_assertions + @scoped.assertions - helpers.map { |name| name.delete_prefix(".") }.uniq.size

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
    def setup = @setup ||= own_setup + @shared_uses.definitions(self)

    # The same, without those of the places that run its shared group.
    def own_setup = @scoped.definitions

    # The same for any two examples with an equal setup.
    def setup_digest = @setup_digest ||= Digest::SHA256.hexdigest(own_setup.map(&:text).sort.join("\0"))

    private

    def left_out? = [*@groups, @call].map(&:left_out).inject(:merge).value?(true)

    # The names in its own code.
    def uses = @uses ||= Names.in([@call.block])

    # The methods it calls that assert something.
    def helpers
      @helpers ||= uses & own_setup.select { |found| found.method? && found.assertions.positive? }.flat_map(&:names)
    end
  end
end

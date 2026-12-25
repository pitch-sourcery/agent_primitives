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

    def skipped? = [@call, *@groups].any?(&:skipped?) || @setup.skips?

    # Its own, and those in the setup it uses.
    def assertions = own_assertions + setup.sum(&:assertions)

    def own_assertions = @own_assertions ||= AssertionCounter.count(@call.block) + (@call.inclusion? ? 1 : 0)

    # Changes when what the example does changes. Its tags do not count.
    def digest
      @digest ||= Digest::SHA256.hexdigest([*@call.untagged_arguments.map { |node| @source.text(node) },
                                            body].join("\n"))
    end

    # The same without the description.
    def body = @body ||= Digest::SHA256.hexdigest(@call.block ? @source.inside(@call.block) : "")

    # The definitions in the file that it depends on.
    def setup = @setup.definitions
  end
end

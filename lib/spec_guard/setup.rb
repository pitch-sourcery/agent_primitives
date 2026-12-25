# frozen_string_literal: true

require_relative "definition_reader"

module SpecGuard
  # The definitions one example depends on, in its own file. Names are looked up
  # the way RSpec does it: from the innermost group outwards.
  class Setup
    # The definitions in one group, or around it. All its examples share them.
    class Scope
      attr_reader :always

      def initialize(around, definitions)
        @around = around
        @always = definitions.select(&:always?)
        @named = definitions.each_with_object({}) do |definition, named|
          definition.names.each { |name| (named[name] ||= []) << definition }
        end
      end

      # Whether it is the shared group with this name.
      def shared?(name) = @around.is_a?(RspecCall) && @around.shared? && @around.description == name

      def named(name) = @named.fetch(name, [])
    end

    IMPLICIT_SUBJECT = %w[is_expected should should_not].freeze

    attr_reader :scopes

    # `scopes` are those around the example, innermost first. When it is `shared`,
    # who runs it can replace what they define.
    def initialize(nodes, scopes, shared: false)
      @nodes = nodes
      @scopes = scopes
      @shared = shared
    end

    def definitions
      @definitions ||= begin
        @found = {}.compare_by_identity
        @scopes.each_with_index do |scope, depth|
          scope.always.each { |found| found.value? ? look_up(found.names.first, 0) : follow(found, depth) }
        end
        uses.uniq.each { |name| look_up(name, 0) }
        @found.keys
      end
    end

    # The assertions in the setup. A method that nothing calls adds none.
    def assertions
      @assertions ||= begin
        used = reached(uses + running.flat_map(&:uses), &:uses)
        definitions.select { |found| !found.method? || used.intersect?(found.names) }.sum(&:assertions)
      end
    end

    # Whether the example is always skipped. `names` is what its own code always uses.
    def skips?(names)
      return true if definitions.any?(&:never?)

      reached(names + running.flat_map do |found|
        certain(found)
      end) { |found| certain(found) }.any? { |name| skip?(name) }
    end

    # Whether a definition can keep the example from running.
    def skippable?(definition) = definition.conditional? || definition.skips.any? { |name| skip?(name) }

    # Whether this is the `skip` or `pending` of RSpec, and not one of the file's own.
    def skip?(name)
      Names::STOPS.include?(name) && definitions.none? { |found| found.names.include?(name.delete_prefix("!")) }
    end

    # How often the loops around the example run it, or nil when that is not known.
    def cases
      cases = definitions.map(&:cases)
      cases.inject(1, :*) if cases.all?
    end

    private

    def uses = @uses ||= Names.in(@nodes)

    def certain(found) = @shared && (found.value? || found.method?) ? [] : found.certain

    # What runs for the example without being called.
    def running = definitions.select { |found| found.always? && !found.method? }

    # The names, and those that the definitions behind them use in turn.
    def reached(names)
      reached = Set.new
      names = names.dup
      scope = Scope.new(nil, definitions)
      while (name = names.shift)
        next unless reached.add?(name)

        scope.named(name).each { |found| names.concat(yield(found)) }
      end
      reached
    end

    def follow(definition, depth)
      return if @found.key?(definition)

      @found[definition] = true
      definition.uses.each do |name|
        next look_up(name, 0) unless name == "super"

        definition.names.each { |own| look_up(own, depth + 1) }
      end
    end

    def look_up(name, from)
      name = "subject" if IMPLICIT_SUBJECT.include?(name)
      depth = (from...@scopes.size).find { |index| @scopes[index].named(name).any? }
      @scopes[depth].named(name).each { |definition| follow(definition, depth) } if depth
    end
  end
end

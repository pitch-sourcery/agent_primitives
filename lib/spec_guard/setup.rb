# frozen_string_literal: true

require_relative "definition"

module SpecGuard
  # The definitions one example depends on, in its own file. Names are looked up
  # the way RSpec does it: from the innermost group outwards.
  class Setup
    IMPLICIT_SUBJECT = %w[is_expected should should_not].freeze

    # `scopes` holds the definitions of each scope, innermost first.
    def initialize(node, scopes)
      @node = node
      @scopes = scopes
    end

    def definitions
      @definitions ||= begin
        @found = {}.compare_by_identity
        @scopes.each_with_index do |scope, depth|
          scope.select(&:applies_to_all?).each { |definition| follow(definition, depth) }
        end
        Definition::Names.in([@node]).each { |name| look_up(name, 0) }
        @found.keys
      end
    end

    def skips? = @scopes.any? { |scope| scope.any?(&:skips?) }

    private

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
      depth = (from...@scopes.size).find { |index| defined_in(index, name).any? }
      defined_in(depth, name).each { |definition| follow(definition, depth) } if depth
    end

    def defined_in(depth, name) = @scopes[depth].select { |definition| definition.names.include?(name) }
  end
end

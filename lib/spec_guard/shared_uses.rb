# frozen_string_literal: true

require_relative "definition"
require_relative "inclusion"
require_relative "setup"

module SpecGuard
  # The places in a file that run the shared group around an example. Each brings
  # its own setup, such as the `let` that the shared example uses.
  class SharedUses
    def initialize(source, index, examples)
      @source = source
      @index = index
      @examples = examples
    end

    # One definition for each place. Another place is only growth.
    def definitions(example)
      group = example.shared_group
      return [] if group.nil?

      @index.uses(group).filter_map do |use|
        inclusion = inclusions[use.node]
        next if inclusion&.skipped?

        Definition.new(source: @source, label: "the use of “#{group}”", node: use.node, parts: [use.node],
                       always: true, growth: true, inner: inclusion ? inner(example, inclusion) : [])
      end
    end

    private

    # The examples that stand for a shared group, by their call.
    def inclusions
      @inclusions ||= @examples.select(&:inclusion?).to_h { |example| [example.node, example] }.compare_by_identity
    end

    # What the example depends on there, and not where it is written.
    def inner(example, inclusion)
      nodes = [example.node, inclusion.node.arguments, inclusion.node.block]
      found = ways(inclusion).flat_map { |scopes| Setup.new(nodes, example.shared_scopes + scopes).definitions }
      found.uniq - example.own_setup
    end

    # The scopes around an example, once for each way to reach it. A shared group
    # can be run from another one. `seen` holds those on the way.
    def ways(example, seen = [])
      group = example.shared_group
      return [example.scopes] if group.nil? || seen.include?(group)

      outer = @index.uses(group).filter_map { |use| inclusions[use.node] }.flat_map { |use| ways(use, [*seen, group]) }
      outer.empty? ? [example.scopes] : outer.map { |scopes| example.shared_scopes + scopes }
    end
  end
end

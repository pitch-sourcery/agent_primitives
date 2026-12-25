# frozen_string_literal: true

require_relative "definition"
require_relative "setup"

module SpecGuard
  # The places in a file that run the shared group around an example. Each brings
  # its own setup, such as the `let` that the shared example uses.
  class SharedUses
    # How many shared groups can run one another before the rest is left out.
    DEPTH = 3

    def initialize(source, index, examples)
      @source = source
      @index = index
      @examples = examples
    end

    # One definition for each way to the example. Another way is only growth.
    def definitions(example)
      routes(example).reject(&:empty?).map do |calls|
        Definition.new(source: @source, label: "the use of “#{example.shared_group.description}”", node: calls.first,
                       parts: calls, always: true, growth: true, inner: inner(example, calls))
      end
    end

    private

    # The calls that lead to an example, nearest first, once for each way there. A
    # shared group can be run from another one, or only from another file.
    def routes(example, depth = 0)
      group = example.shared_group
      calls = group && depth < DEPTH ? @index.calls_of(group) : []
      return [[]] if calls.empty?

      calls.flat_map do |call|
        inclusion = inclusions[call]
        next [[call]] if inclusion.nil?

        inclusion.skipped? ? [] : routes(inclusion, depth + 1).map { |outer| [call, *outer] }
      end
    end

    # What the example depends on there, and not where it is written.
    def inner(example, calls)
      nodes = [example.node, *calls.flat_map { |call| [call.arguments, call.block] }]
      *between, last = inclusions.values_at(*calls).compact
      scopes = [example, *between].flat_map(&:shared_scopes) + (last ? last.scopes : [])
      Setup.new(nodes, scopes).definitions - example.own_setup
    end

    # The examples that stand for a shared group, by their call.
    def inclusions
      @inclusions ||= @examples.select(&:inclusion?).to_h { |example| [example.node, example] }.compare_by_identity
    end
  end
end

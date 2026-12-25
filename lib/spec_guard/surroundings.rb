# frozen_string_literal: true

require_relative "definition"
require_relative "file_index"
require_relative "lists"

module SpecGuard
  # Describes what stands around examples and decides whether, and how often, they
  # run: a loop, a condition, a method that defines them, or the group itself.
  class Surroundings
    def initialize(source, index, lists)
      @source = source
      @index = index
      @lists = lists
    end

    # A list kept under a name counts as if it stood in the loop.
    def loop(node)
      list = node.receiver && @lists.resolve(node.receiver)
      around(node, "the `#{node.name}` around it", [list, node.arguments, node.block.parameters],
             cases: @lists.size(node))
    end

    # One branch of an `if` or `unless`.
    def branch(node, first:)
      word = node.is_a?(Prism::UnlessNode) ? "unless" : "if"
      around(node, "the `#{first ? word : "else` of `#{word}"}` around it", [node.predicate],
             runs: Reach.truth(node.predicate, negate: first == node.is_a?(Prism::UnlessNode)))
    end

    # Anything else that decides whether the examples in it run. `runs` is whether
    # they always or never do, or nil.
    def condition(node, word, parts, runs: nil) = around(node, "the `#{word}` around it", parts, runs: runs)

    # A method that defines examples runs them once for each call of it.
    def method(node)
      around(node, "the use of `#{node.name}`", [node.parameters, *@index.calls(node.name)],
             cases: @index.times(node.name))
    end

    # The class a group describes, its metadata, and what includes a shared group.
    def group(call)
      found = []
      if (subject = call.described)
        found << Definition.new(source: @source, label: "`described_class`", node: call.node, parts: [subject],
                                names: %w[described_class subject])
      end
      if call.metadata.any?
        found << around(call.node, "the metadata of `#{call.name}`", call.metadata,
                        runs: call.conditional? ? nil : true)
      end
      uses = call.shared? ? @index.uses(call.description).map(&:node) : []
      found << around(uses.first, "the use of “#{call.description}”", uses) if uses.any?
      found
    end

    private

    def around(node, label, parts, **)
      Definition.new(source: @source, label: label, node: node, parts: parts, always: true, **)
    end
  end
end

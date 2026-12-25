# frozen_string_literal: true

require_relative "definition"

module SpecGuard
  # Describes what stands around examples and decides whether, and how often, they
  # run: a loop, a condition, a method that defines them, or the group itself.
  class Surroundings
    # `calls` are all the calls in the file.
    def initialize(source, calls)
      @source = source
      @calls = calls
    end

    def loop(node)
      around(node, "the `#{node.name}` around it", [node.receiver, node.arguments, node.block.parameters],
             cases: self.class.size(node.receiver, node.name))
    end

    # One branch of an `if` or `unless`.
    def branch(node, first:)
      word = node.is_a?(Prism::UnlessNode) ? "unless" : "if"
      around(node, "the `#{first ? word : "else` of `#{word}"}` around it", [node.predicate],
             **outcome(Reach.truth(node.predicate, negate: first == node.is_a?(Prism::UnlessNode))))
    end

    # Anything else that decides whether the examples in it run. `runs` is whether
    # they always or never do, or nil.
    def condition(node, word, parts, runs: nil) = around(node, "the `#{word}` around it", parts, **outcome(runs))

    # A method that defines examples runs them once for each call of it.
    def method(node)
      calls = @calls.select { |call| call.name == node.name }
      around(node, "the use of `#{node.name}`", [node.parameters, *calls], cases: calls.size,
                                                                           conditional: calls.empty?)
    end

    # The class a group describes, its metadata, and what includes a shared group.
    def group(call)
      found = []
      if (subject = call.described)
        found << Definition.new(source: @source, label: "`described_class`", node: call.node, parts: [subject],
                                names: %w[described_class subject])
      end
      found << around(call.node, "the metadata of `#{call.name}`", call.metadata) if call.metadata.any?
      uses = call.shared? ? @calls.select { |node| Inclusion.of?(node, call.description) } : []
      found << around(uses.first, "the use of “#{call.description}”", uses) if uses.any?
      found
    end

    # How many items a list written out in the code has, or nil.
    def self.size(node, message = nil)
      case node
      when Prism::ArrayNode, Prism::HashNode then node.elements.size if node.elements.grep(Prism::SplatNode).empty?
      when Prism::IntegerNode then node.value if message == :times
      when Prism::CallNode then size(node.receiver) if node.name == :freeze
      end
    end

    private

    def outcome(runs) = { never: runs == false, conditional: runs.nil? }

    def around(node, label, parts, **)
      Definition.new(source: @source, label: label, node: node, parts: parts, always: true, **)
    end
  end
end

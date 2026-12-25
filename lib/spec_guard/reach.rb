# frozen_string_literal: true

require "prism"

module SpecGuard
  # Tells, from the text alone, what code always or never runs.
  module Reach
    SKIPS = %w[skip pending].freeze
    JUMPS = [Prism::NextNode, Prism::ReturnNode, Prism::BreakNode].freeze
    ALWAYS = [Prism::TrueNode, Prism::StringNode, Prism::InterpolatedStringNode, Prism::SymbolNode,
              Prism::IntegerNode, Prism::ArrayNode, Prism::HashNode].freeze
    NEVER = [Prism::FalseNode, Prism::NilNode].freeze

    # A jump inside one of these does not leave the code around it.
    CLOSED = [Prism::BlockNode, Prism::LambdaNode, Prism::DefNode, Prism::WhileNode, Prism::UntilNode,
              Prism::ForNode].freeze

    module_function

    # Nothing after it in the same block runs.
    def jump?(node) = JUMPS.include?(node.class)

    # Whether what comes after it may not run.
    def jumps?(node)
      jump?(node) || (!CLOSED.include?(node.class) && node.compact_child_nodes.any? { |child| jumps?(child) })
    end

    # What a condition always is, or nil when that is only known at run time.
    # `negate` is for what runs when it is false.
    def truth(node, negate: false)
      return !negate if ALWAYS.include?(node.class)

      negate if NEVER.include?(node.class)
    end

    # Whether an `if` or `unless` always or never runs its first branch, or nil.
    def taken(node) = truth(node.predicate, negate: node.is_a?(Prism::UnlessNode))

    # The parts of an `if` or `unless` that can run after its condition.
    def branches(node)
      taken = taken(node)
      node.compact_child_nodes.reject do |child|
        child.equal?(node.predicate) || (!taken.nil? && child.equal?(node.statements) != taken)
      end
    end
  end
end

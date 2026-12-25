# frozen_string_literal: true

require "prism"

module SpecGuard
  # Tells, from the text alone, what code never runs.
  module Reach
    SKIPS = %w[skip pending].freeze
    JUMPS = [Prism::NextNode, Prism::ReturnNode, Prism::BreakNode].freeze
    ALWAYS = [Prism::TrueNode, Prism::StringNode, Prism::InterpolatedStringNode, Prism::SymbolNode,
              Prism::IntegerNode, Prism::ArrayNode, Prism::HashNode].freeze
    NEVER = [Prism::FalseNode, Prism::NilNode].freeze

    # These take a block that need not run.
    LAZY = %w[lambda proc expect define_method define_singleton_method].freeze

    module_function

    # Nothing after it in the same block runs.
    def jump?(node) = JUMPS.include?(node.class)

    # What a condition always is, or nil when that is only known at run time.
    # `negate` is for what runs when it is false.
    def truth(node, negate: false)
      return !negate if ALWAYS.include?(node.class)

      negate if NEVER.include?(node.class)
    end

    # Whether an `if` or `unless` always or never runs its first branch, or nil.
    def taken(node) = truth(node.predicate, negate: node.is_a?(Prism::UnlessNode))

    # The name of the `skip` or `pending` that a piece of code always reaches, or
    # nil. One behind a condition still lets the example run somewhere.
    def skip_in(node)
      case node
      when Prism::BlockNode, Prism::ParenthesesNode then skip_in(node.body)
      when Prism::BeginNode then skip_in(node.statements)
      when Prism::AndNode, Prism::OrNode then skip_in(node.left)
      when Prism::IfNode, Prism::UnlessNode then taken(node) ? skip_in(node.statements) : nil
      when Prism::StatementsNode then first_skip(node.body)
      when Prism::CallNode then skip_call(node)
      end
    end

    def first_skip(statements)
      statements.take_while { |statement| !jump?(statement) }.filter_map { |statement| skip_in(statement) }.first
    end

    def skip_call(node)
      return unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)

      name = node.name.to_s
      return name if SKIPS.include?(name)

      skip_in(node.block) unless LAZY.include?(name)
    end
  end
end

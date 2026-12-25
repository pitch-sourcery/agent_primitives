# frozen_string_literal: true

require_relative "names"
require_relative "reach"

module SpecGuard
  # The names that a piece of code uses every time it runs: not those behind a
  # condition, after a possible `return`, or in a block that may not be called.
  class Certain < Names
    # These always call their block.
    CALLERS = %i[tap then aggregate_failures].freeze

    # With `blocks`, every method is taken to call its block.
    def initialize(blocks: false)
      super()
      @blocks = blocks
    end

    def visit_call_node(node)
      return super if (@blocks || CALLERS.include?(node.name)) && !node.safe_navigation?

      add_call(node)
      [node.receiver, (node.arguments unless node.safe_navigation?)].compact.each { |child| child.accept(self) }
    end

    def visit_statements_node(node)
      node.body.each do |statement|
        @statements[statement] = true
        statement.accept(self)
        break if Reach.jumps?(statement)
      end
    end

    def visit_if_node(node)
      node.predicate.accept(self)
      branches = Reach.branches(node)
      return branches.each { |branch| branch.accept(self) } unless Reach.taken(node).nil?

      in_all(branches) if branches.size == 2
    end
    alias visit_unless_node visit_if_node

    def visit_and_node(node)
      @statements[node.left] = true
      node.left.accept(self)
    end
    alias visit_or_node visit_and_node

    def visit_while_node(node) = node.predicate.accept(self)
    alias visit_until_node visit_while_node

    def visit_case_node(node)
      node.predicate&.accept(self)
      branches = node.compact_child_nodes - [node.predicate]
      in_all(branches) if branches.last.is_a?(Prism::ElseNode)
    end
    alias visit_case_match_node visit_case_node

    def visit_for_node(node) = node.collection.accept(self)

    def visit_begin_node(node) = [node.statements, node.ensure_clause].compact.each { |part| part.accept(self) }

    def visit_rescue_modifier_node(node) = node.expression.accept(self)

    def visit_lambda_node(_node) = nil
    alias visit_def_node visit_lambda_node

    # What `||=` and `&&=` assign may not be needed.
    %w[local_variable instance_variable class_variable global_variable constant constant_path call index]
      .product(%w[or and]).each { |kind, word| alias_method :"visit_#{kind}_#{word}_write_node", :visit_lambda_node }

    private

    # One of the branches always runs, so what they share is certain.
    def in_all(branches)
      @names.concat(branches.map { |branch| self.class.in([branch], blocks: @blocks) }.inject(:&))
    end
  end
end

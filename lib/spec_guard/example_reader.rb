# frozen_string_literal: true

require_relative "surroundings"

module SpecGuard
  # Finds the calls that define examples and groups, each with the scopes around
  # it, outermost first: a group as an RspecCall, anything else as a Definition. It
  # does not look for examples inside an example, or after a `return` or `next` that
  # keeps them from being defined.
  class ExampleReader < Prism::Visitor
    def initialize(surroundings, &block)
      super()
      @surroundings = surroundings
      @found = block
      @scopes = []
    end

    def visit_call_node(node)
      call = RspecCall.from(node)
      if call
        @found.call(call, @scopes.dup)
        within(call) { super } if call.group?
      elsif node.block.is_a?(Prism::BlockNode)
        within(@surroundings.loop(node)) { super }
      else
        super
      end
    end

    def visit_statements_node(node)
      node.body.each do |statement|
        statement.accept(self)
        break if Reach.jump?(statement)
      end
    end

    def visit_if_node(node) = branches(node)

    def visit_unless_node(node) = branches(node)

    def visit_case_node(node) = condition(node, "case", [node.predicate]) { super }

    def visit_when_node(node) = condition(node, "when", node.conditions) { super }

    def visit_case_match_node(node) = condition(node, "case", [node.predicate]) { super }

    def visit_in_node(node) = condition(node, "in", [node.pattern]) { super }

    def visit_for_node(node) = condition(node, "for", [node.collection]) { super }

    def visit_lambda_node(node) = condition(node, "lambda", [node.parameters]) { super }

    # After `begin … end`, the condition is looked at only when the code has run.
    def visit_while_node(node)
      runs = node.begin_modifier? || Reach.truth(node.predicate, negate: node.is_a?(Prism::UntilNode))
      condition(node, node.keyword_loc.slice, [node.predicate], runs: runs) { super }
    end
    alias visit_until_node visit_while_node

    def visit_and_node(node) = condition(node, "and", [node.left], runs: Reach.truth(node.left)) { super }

    def visit_or_node(node)
      condition(node, "or", [node.left], runs: Reach.truth(node.left, negate: true)) { super }
    end

    # Methods that define no examples are not worth a look at who calls them.
    def visit_def_node(node)
      within(@surroundings.method(node)) { super } if RspecCall.in?(node)
    end

    private

    # Prism has renamed the method that returns the `else` part.
    def branches(node)
      node.compact_child_nodes.each do |child|
        within(@surroundings.branch(node, first: child.equal?(node.statements))) { child.accept(self) }
      end
    end

    def condition(node, word, parts, **, &)
      within(@surroundings.condition(node, word, parts, **), &)
    end

    def within(scope)
      @scopes.push(scope)
      yield
      @scopes.pop
    end
  end
end

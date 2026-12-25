# frozen_string_literal: true

require "prism"
require_relative "reach"

module SpecGuard
  # Counts the assertions under a node. `expect(x)` counts only with its `.to`, and
  # code after a bare `return` or `next` never runs.
  class AssertionCounter < Prism::Visitor
    SUBJECTS = %w[expect is_expected are_expected expect_any_instance_of expect_all_instances_of].freeze
    VERBS = %w[to not_to to_not].freeze
    NAMED = /\A(?:assert|refute|should)(?:_|\z)|\Aexpect_/

    def self.count(node) = node.nil? ? 0 : new.tap { |counter| node.accept(counter) }.count

    attr_reader :count

    def initialize
      super
      @count = 0
    end

    def visit_call_node(node)
      @count += 1 if assertion?(node)
      super
    end

    def visit_if_node(node) = Reach.taken(node) == false ? visit_else(node) : super

    def visit_unless_node(node) = Reach.taken(node) == false ? visit_else(node) : super

    def visit_statements_node(node)
      node.body.each do |statement|
        statement.accept(self)
        break if Reach.jump?(statement)
      end
    end

    private

    # Prism has renamed the method that returns the `else` part.
    def visit_else(node)
      node.compact_child_nodes.each { |child| child.accept(self) unless child.equal?(node.statements) }
    end

    def assertion?(node)
      name = node.name.to_s
      return NAMED.match?(name) unless SUBJECTS.include?(name) || VERBS.include?(name)

      VERBS.include?(name) && node.receiver.is_a?(Prism::CallNode) && node.receiver.receiver.nil? &&
        SUBJECTS.include?(node.receiver.name.to_s)
    end
  end
end

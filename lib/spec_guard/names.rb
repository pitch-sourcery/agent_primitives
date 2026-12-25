# frozen_string_literal: true

require "prism"
require_relative "rspec_call"

module SpecGuard
  # Collects the names a piece of code uses, one entry for each use:
  #
  #   total          a method called on nothing or on self, or a constant
  #   .total         a method called on something else
  #   =total         a local variable, which cannot be a `let`
  #   =total.round   a method called on a local variable
  #   shared total   the shared group "total"
  #   ?.*_user       any method whose name matches, as in `send("#{role}_user")`
  #   !skip          `skip` or `pending` as a statement, and not as a value, which is a `let`
  class Names < Prism::Visitor
    STOPS = Reach::SKIPS.map { |name| "!#{name}" }.freeze
    # These use a method that one of their arguments names.
    SENDERS = %i[send __send__ public_send method alias_method alias_matcher define_negated_matcher].freeze

    # Of those, the ones that call it.
    CALLS = %i[send __send__ public_send method].freeze
    OWN = %w[self self.class].freeze

    attr_reader :names

    def self.in(nodes, **) = new(**).tap { |visitor| nodes.compact.each { |node| node.accept(visitor) } }.names

    def initialize
      super
      @names = []
      @statements = {}.compare_by_identity
    end

    def visit_call_node(node)
      add_call(node)
      super
    end

    def visit_statements_node(node)
      node.body.each { |statement| @statements[statement] = true }
      super
    end

    # Such as `ready? or skip`, or `skip and return`.
    def visit_or_node(node)
      [node.left, node.right].each { |side| @statements[side] = true }
      super
    end
    alias visit_and_node visit_or_node

    def visit_constant_read_node(node) = @names << node.name.to_s

    def visit_local_variable_read_node(node) = @names << "=#{node.name}"

    def visit_it_local_variable_read_node(_node) = @names << "=it"

    def visit_super_node(node)
      @names << "super"
      super
    end

    def visit_forwarding_super_node(node)
      @names << "super"
      super
    end

    private

    def add_call(node)
      arguments = node.arguments&.arguments.to_a
      @names << called(node)
      @names << "!#{node.name}" if stop?(node)
      @names.concat(arguments.filter_map { |name| RspecCall.text_of(name) }) if SENDERS.include?(node.name)
      @names << any_like(arguments.first) if any?(node)
      @names << "shared #{RspecCall.text_of(arguments.first)}" if Inclusion.call?(node)
    end

    # Whether it calls a method of its own whose name is only known at run time.
    def any?(node)
      CALLS.include?(node.name) && own?(node) && !node.arguments.nil? &&
        !RspecCall::NAMED.include?(node.arguments.arguments.first.class)
    end

    def any_like(name)
      "?#{name.is_a?(Prism::InterpolatedStringNode) ? Inclusion.pattern(name).source : '.*'}"
    end

    def own?(node) = node.receiver.nil? || OWN.include?(node.receiver.slice)

    def stop?(node)
      Reach::SKIPS.include?(@names.last) && (@statements.key?(node) || !node.arguments.nil?)
    end

    def called(node)
      return "=it" if it?(node)
      return node.name.to_s if own?(node)

      variable = "=#{node.receiver.slice}" if node.receiver.is_a?(Prism::LocalVariableReadNode) || it?(node.receiver)
      "#{variable}.#{node.name}"
    end

    # The block parameter `it`, which older versions of Prism read as a call.
    def it?(node)
      node.type == :it_local_variable_read_node ||
        (node.is_a?(Prism::CallNode) && node.name == :it && [node.receiver, node.arguments, node.block].none?)
    end
  end
end

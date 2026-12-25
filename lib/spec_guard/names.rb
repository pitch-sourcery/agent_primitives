# frozen_string_literal: true

require "prism"
require_relative "rspec_call"

module SpecGuard
  # Collects the names a piece of code uses. A local variable is marked with `=`,
  # because it cannot be a `let`.
  class Names < Prism::Visitor
    # These use a method that one of their arguments names.
    SENDERS = %i[send __send__ public_send method alias_method alias_matcher define_negated_matcher].freeze

    attr_reader :names

    # One entry for each use.
    def self.in(nodes) = new.tap { |visitor| nodes.compact.each { |node| node.accept(visitor) } }.names

    def initialize
      super
      @names = []
    end

    def visit_call_node(node)
      @names << node.name.to_s if node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
      arguments = node.arguments&.arguments.to_a
      @names.concat(arguments.filter_map { |name| RspecCall.text_of(name) }) if SENDERS.include?(node.name)
      @names << "shared #{RspecCall.text_of(arguments.first)}" if Inclusion.call?(node)
      super
    end

    def visit_constant_read_node(node) = @names << node.name.to_s

    def visit_local_variable_read_node(node) = @names << "=#{node.name}"

    def visit_super_node(node)
      @names << "super"
      super
    end

    def visit_forwarding_super_node(node)
      @names << "super"
      super
    end
  end
end

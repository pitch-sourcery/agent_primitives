# frozen_string_literal: true

require "prism"

module SpecGuard
  # The calls that run a shared group.
  module Inclusion
    # These stand for every example of the group, so losing one counts. Their
    # options go to the group and hold no tags.
    EXAMPLES = %w[it_behaves_like it_should_behave_like include_examples].freeze
    ALL = [*EXAMPLES, "include_context"].freeze

    module_function

    def call?(node) = ALL.include?(node.name.to_s) && !node.arguments.nil?

    # Whether a call names the group in its first argument. Any call may be one
    # that runs it, because RSpec lets a project add its own.
    def of?(node, group)
      argument = node.arguments&.arguments&.first
      case argument
      when nil then false
      when Prism::StringNode, Prism::SymbolNode
        argument.unescaped == group && (call?(node) || RspecCall.from(node).nil?)
      when Prism::InterpolatedStringNode then call?(node) && pattern(argument).match?(group)
      else call?(node)
      end
    end

    # What a string with parts filled in at run time can be.
    def pattern(string)
      parts = string.parts.map { |part| part.is_a?(Prism::StringNode) ? Regexp.escape(part.unescaped) : ".*" }
      /\A#{parts.join}\z/m
    end
  end
end

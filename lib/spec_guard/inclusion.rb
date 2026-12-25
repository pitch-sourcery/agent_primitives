# frozen_string_literal: true

require "prism"

module SpecGuard
  # The calls that run a shared group.
  module Inclusion
    # These stand for every example of the group, so losing one counts. Their
    # options go to the group and hold no tags.
    EXAMPLES = %w[it_behaves_like it_should_behave_like include_examples].freeze
    ALL = [*EXAMPLES, "include_context"].freeze
    # These run the group's code right where they are, so its `let` and hooks count
    # for every example there. The others make a new group for it.
    MERGED = %w[include_examples include_context].freeze

    module_function

    def call?(node) = ALL.include?(node.name.to_s) && !node.arguments.nil?

    def merged?(node) = call?(node) && MERGED.include?(node.name.to_s)

    # The group that a call names in its first argument, `:any` when that is only
    # known at run time, or nil. Any call may be one that runs a group, because
    # RSpec lets a project add its own.
    def name(node)
      arguments = node.arguments&.arguments.to_a
      # Such as `base.send(:include_examples, "total")`.
      argument = arguments.find { |found| !found.is_a?(Prism::SymbolNode) || !ALL.include?(found.unescaped) }
      return argument.unescaped if argument.is_a?(Prism::StringNode) || argument.is_a?(Prism::SymbolNode)

      :any if call?(node)
    end

    # Whether the call can run the group with this name.
    def of?(node, group)
      name = name(node)
      return name == group unless name == :any

      argument = node.arguments.arguments.first
      !argument.is_a?(Prism::InterpolatedStringNode) || pattern(argument).match?(group)
    end

    # What a string with parts filled in at run time can be.
    def pattern(string)
      parts = string.parts.map { |part| part.is_a?(Prism::StringNode) ? Regexp.escape(part.unescaped) : ".*" }
      /\A#{parts.join}\z/m
    end
  end
end

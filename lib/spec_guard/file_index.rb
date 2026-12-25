# frozen_string_literal: true

require "prism"
require_relative "inclusion"
require_relative "rspec_call"

module SpecGuard
  # The methods that a spec file defines and calls, and the shared groups it
  # includes, wherever it does so.
  class FileIndex < Prism::Visitor
    # A call that may run a shared group. `within` is the shared group around it.
    Use = Data.define(:node, :within)

    # Ruby calls these itself.
    CALLBACKS = %i[included extended inherited prepended].freeze

    attr_reader :methods

    def initialize
      super
      @calls = Hash.new { |calls, name| calls[name] = [] }
      @repeated = {}.compare_by_identity
      @symbols = CALLBACKS.to_h { |name| [name.to_s, true] }
      @uses = []
      @methods = []
      @around = []
    end

    def visit_call_node(node)
      call = RspecCall.from(node)
      @calls[node.name] << node
      @repeated[node] = true if @around.include?(:block)
      @uses << Use.new(node: node, within: @around.grep(String).last) if use?(call)
      @around.push(kind(call, node))
      super
      @around.pop
    end

    def visit_def_node(node)
      @methods << node
      super
    end

    def visit_symbol_node(node) = @symbols[node.unescaped] = true

    def calls(name) = @calls.fetch(name, [])

    # How often a method is called, or nil when that cannot be counted.
    def times(name)
      calls = calls(name)
      calls.size unless calls.any? { |node| @repeated[node] } || (calls.empty? && @symbols[name.to_s])
    end

    # The calls that may run the shared group with this name.
    def uses(group)
      @named ||= @uses.group_by { |use| Inclusion.name(use.node) }
      @named.fetch(group, []) + @named.fetch(:any, []).select { |use| Inclusion.of?(use.node, group) }
    end

    private

    # Not a call that defines something, nor one inside an example.
    def use?(call) = (call.nil? || call.inclusion?) && !@around.include?(:example)

    # What a call puts around the code in its block.
    def kind(call, node)
      return (:block if node.block.is_a?(Prism::BlockNode)) if call.nil?
      return call.inclusion? ? nil : :example if call.example?

      call.description if call.shared? && call.plain?
    end
  end
end

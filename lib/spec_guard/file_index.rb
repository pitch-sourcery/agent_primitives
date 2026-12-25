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
    CALLBACKS = %i[included extended inherited prepended initialize].freeze

    attr_reader :methods

    def initialize
      super
      @calls = Hash.new { |calls, name| calls[name] = [] }
      @repeated = {}.compare_by_identity
      @symbols = CALLBACKS.to_h { |name| [name.to_s, true] }
      @uses = []
      @groups = Hash.new { |groups, name| groups[name] = [] }
      @parents = []
      @sent = false
      @methods = []
      @around = []
    end

    def visit_call_node(node)
      call = RspecCall.from(node)
      @calls[node.name] << node
      @sent = true if sent?(node)
      @repeated[node] = true if @around.include?(:block)
      @uses << Use.new(node: node, within: @around.grep(String).last) if use?(call)
      @around.push(kind(call, node))
      call&.group? ? within(call) { super } : super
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
      calls.size unless calls.any? { |node| @repeated[node] } || (calls.empty? && (@sent || @symbols[name.to_s]))
    end

    # The shared group that a call runs, when it is in this file: the last one of
    # that name before the call, in a group that is around the call as well.
    def shared_group(node)
      place = node.location.start_offset
      groups = @groups.fetch(Inclusion.name(node), [])
      groups.reverse.find do |group, parent|
        group.node.location.end_offset <= place && (parent.nil? || parent.location.end_offset > place)
      end&.first
    end

    # The calls that may run this shared group, and not another one of its name.
    def calls_of(group)
      uses(group.description).map(&:node).select do |node|
        found = shared_group(node)
        found.nil? || found.node.equal?(group.node)
      end
    end

    # The calls that may run the shared group with this name.
    def uses(group)
      @named ||= @uses.group_by { |use| Inclusion.name(use.node) }
      @named.fetch(group, []) + @named.fetch(:any, []).select { |use| Inclusion.of?(use.node, group) }
    end

    private

    def within(call)
      @groups[call.description] << [call, @parents.last] if call.shared?
      @parents.push(call.node)
      yield
      @parents.pop
    end

    # Not a call that defines something, nor one inside an example.
    def use?(call) = (call.nil? || call.inclusion?) && !@around.include?(:example)

    # Whether it calls a method whose name is only known at run time.
    def sent?(node)
      name = node.arguments&.arguments&.first
      Names::SENDERS.include?(node.name) && !name.nil? && !RspecCall::NAMED.include?(name.class)
    end

    # What a call puts around the code in its block.
    def kind(call, node)
      return (:block if node.block.is_a?(Prism::BlockNode)) if call.nil?
      return call.inclusion? ? nil : :example if call.example?

      call.description if call.shared? && call.plain?
    end
  end
end

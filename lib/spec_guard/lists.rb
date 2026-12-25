# frozen_string_literal: true

require "prism"

module SpecGuard
  # The lists written out in a file, to tell how often a loop over one runs.
  class Lists < Prism::Visitor
    # These leave a list as long as it was.
    SAME_SIZE = %i[each each_with_index with_index each_with_object with_object each_pair each_entry map collect
                   flat_map reverse shuffle sort sort_by to_a entries freeze dup].freeze
    # After one of these, a list is not what was written.
    CHANGES = %i[<< push append concat unshift prepend insert []= merge! store update delete delete_if reject!
                 select! keep_if clear replace shift pop].freeze
    NAMES = [Prism::ConstantReadNode, Prism::LocalVariableReadNode].freeze

    def initialize
      super
      @written = Hash.new { |written, name| written[name] = [] }
      @changed = []
    end

    def visit_constant_write_node(node)
      @written[node.name] << node
      super
    end
    alias visit_local_variable_write_node visit_constant_write_node

    def visit_local_variable_operator_write_node(node)
      @changed << node.name
      super
    end

    def visit_call_node(node)
      @changed << node.receiver.name if CHANGES.include?(node.name) && NAMES.include?(node.receiver.class)
      super
    end

    # The list behind a name, or the node itself when that is not known.
    def resolve(node)
      return resolve(only_statement(node)) if only_statement(node)
      return node unless NAMES.include?(node.class) && !@changed.include?(node.name)

      written = @written[node.name].reverse.find { |write| write.location.start_offset < node.location.start_offset }
      written ? without_freeze(written.value) : node
    end

    # How many items there are, or nil when that is not known.
    def size(node)
      node = resolve(node)
      case node
      when Prism::ArrayNode then node.elements.size if node.elements.none?(Prism::SplatNode)
      when Prism::HashNode then node.elements.size if node.elements.none?(Prism::AssocSplatNode)
      when Prism::RangeNode then range_size(node)
      when Prism::CallNode then result_size(node)
      end
    end

    private

    def without_freeze(node) = node.is_a?(Prism::CallNode) && node.name == :freeze ? node.receiver : node

    # What a pair of brackets holds.
    def only_statement(node)
      return unless node.is_a?(Prism::ParenthesesNode) && node.body.is_a?(Prism::StatementsNode)

      node.body.body.first if node.body.body.one?
    end

    def range_size(node)
      ends = [node.left, node.right]
      Range.new(*ends.map(&:value), node.exclude_end?).size if ends.all?(Prism::IntegerNode)
    end

    def result_size(node)
      return node.receiver.value if node.name == :times && node.receiver.is_a?(Prism::IntegerNode)

      size(node.receiver) if node.receiver && SAME_SIZE.include?(node.name)
    end
  end
end

# frozen_string_literal: true

require "prism"

module SpecGuard
  # The lists written out in a file, to tell how often a loop over one runs.
  class Lists < Prism::Visitor
    # These leave a list as long as it was.
    SAME_SIZE = %i[each each_with_index with_index each_with_object with_object each_pair each_entry map collect
                   flat_map reverse shuffle sort sort_by to_a entries keys values freeze dup].freeze
    # These take the number of items that they are given.
    SOME = %i[first last take].freeze
    # After one of these, a list is not what was written.
    CHANGES = %i[<< push append concat unshift prepend insert []= merge! store update delete delete_if reject!
                 select! keep_if clear replace shift pop].freeze

    # A local variable or a constant. It is `unsure` when what it holds depends on
    # more than the last value written to it.
    Name = Struct.new(:writes, :reads, :unsure)

    def initialize
      super
      @constants = names
      @scopes = []
      @read = {}.compare_by_identity
      @branches = 0
    end

    # What a variable is depends on the block or method it is in.
    def visit_program_node(node)
      @scopes.push(names)
      super
      @scopes.pop
    end
    %i[block lambda def class module singleton_class].each do |kind|
      alias_method :"visit_#{kind}_node", :visit_program_node
    end

    # Code in one of these may not run.
    def visit_if_node(node)
      @branches += 1
      super
      @branches -= 1
    end
    %i[unless case case_match while until for rescue rescue_modifier and or].each do |kind|
      alias_method :"visit_#{kind}_node", :visit_if_node
    end

    def visit_begin_node(node) = node.rescue_clause ? visit_if_node(node) : super

    def visit_local_variable_write_node(node)
      name = find(node)
      name.writes << node
      # A block that writes to a variable outside it can run at any time.
      name.unsure = true if @branches.positive? || (node.is_a?(Prism::LocalVariableWriteNode) && node.depth.positive?)
      super
    end
    alias visit_constant_write_node visit_local_variable_write_node

    # Such as `list += […]` or `list, other = …`.
    def visit_local_variable_target_node(node)
      find(node).unsure = true
      super
    end
    %i[local_variable_operator_write local_variable_or_write local_variable_and_write constant_operator_write
       constant_or_write constant_and_write constant_target].each do |kind|
      alias_method :"visit_#{kind}_node", :visit_local_variable_target_node
    end

    def visit_local_variable_read_node(node)
      @read[node] = find(node).tap { |name| name.reads += 1 }
    end
    alias visit_constant_read_node visit_local_variable_read_node

    def visit_call_node(node)
      super
      changed(node.receiver) if CHANGES.include?(node.name)
    end

    # Such as `list[0] ||= 1`.
    def visit_index_or_write_node(node)
      super
      changed(node.receiver)
    end
    alias visit_index_and_write_node visit_index_or_write_node
    alias visit_index_operator_write_node visit_index_or_write_node

    # The list behind a name, or the node itself when that is not known.
    def resolve(node)
      return resolve(only_statement(node)) if only_statement(node)

      name = @read[node]
      return node if name.nil? || name.unsure

      written = name.writes.reverse.find { |write| write.location.end_offset <= node.location.start_offset }
      written ? resolve(without_freeze(written.value)) : node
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

    # Whether there are certainly no items. A list that other code uses as well may
    # be filled there.
    def empty?(node)
      size(node)&.zero? && !used_elsewhere?(node)
    end

    private

    def names = Hash.new { |names, name| names[name] = Name.new(writes: [], reads: 0, unsure: false) }

    def find(node) = (node.respond_to?(:depth) ? @scopes[-1 - node.depth] : @constants)[node.name]

    def changed(node)
      @read[node].unsure = true if @read.key?(node)
    end

    def used_elsewhere?(node)
      return used_elsewhere?(node.receiver) if node.is_a?(Prism::CallNode)

      name = @read[node]
      !name.nil? && (name.reads > 1 || name.writes.any? { |write| used_elsewhere?(write.value) })
    end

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

      all = size(node.receiver) if node.receiver
      return all if all.nil? || SAME_SIZE.include?(node.name)
      return [all, count(node)].compact.min if SOME.include?(node.name)

      size(node.arguments.arguments.first)&.+(all) if node.name == :+
    end

    # The number in `first(2)`.
    def count(node)
      wanted = node.arguments&.arguments&.first
      wanted.value if wanted.is_a?(Prism::IntegerNode)
    end
  end
end

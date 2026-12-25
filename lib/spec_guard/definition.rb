# frozen_string_literal: true

require "prism"

module SpecGuard
  # Something in a spec file that an example can depend on: a `let`, a `before`, a
  # helper method, a constant, or a loop or condition around it.
  class Definition
    LET = /\Alet(?:!|_|\z)/
    SUBJECTS = %w[subject subject!].freeze
    HOOKS = %w[before after around prepend_before append_before prepend_after append_after before_all].freeze

    # Finds the definitions directly in a group or a file, but not in the groups
    # and examples inside it.
    class Reader < Prism::Visitor
      attr_reader :definitions

      def self.read(source, node)
        reader = new(source)
        node&.accept(reader)
        reader.definitions
      end

      def initialize(source)
        super()
        @source = source
        @definitions = []
      end

      def visit_call_node(node)
        call = RspecCall.from(node)
        return shared(call) if call

        definition = Definition.from_call(@source, node)
        definition ? @definitions << definition : super
      end

      def visit_def_node(node)
        add("the method `#{node.name}`", [node.name.to_s], node, [node.parameters, node.body])
      end

      def visit_class_node(node) = add_constant("the class ", node.constant_path, node, [node.superclass, node.body])

      def visit_module_node(node) = add_constant("the module ", node.constant_path, node, [node.body])

      def visit_constant_path_write_node(node) = add_constant("", node.target, node, [node.value])

      def visit_multi_write_node(node)
        targets = node.lefts.select { |target| target.respond_to?(:name) }
        names = targets.map { |target| target.is_a?(Prism::LocalVariableTargetNode) ? "=#{target.name}" : target.name.to_s }
        add("`#{targets.map(&:name).join(', ')}`", names, node, [node.value])
      end

      def visit_constant_write_node(node) = add("`#{node.name}`", [node.name.to_s], node, [node.value])

      def visit_local_variable_write_node(node) = add("`#{node.name}`", ["=#{node.name}"], node, [node.value])

      private

      # A constant in a namespace is found by the first part of its name, which is
      # what code that uses it has to say.
      def add_constant(kind, path, node, parts)
        add("#{kind}`#{path.slice}`", [path.slice.delete_prefix("::").split("::").first], node, parts)
      end

      def shared(call)
        return unless call.shared?

        add("the shared group “#{call.description}”", ["shared #{call.description}"], call.node, [call.block])
      end

      def add(label, names, node, parts)
        @definitions << Definition.new(source: @source, label: label, names: names, node: node, parts: parts)
      end
    end

    # Collects the names a piece of code uses. A local variable is marked with `=`,
    # because it cannot be a `let`.
    class Names < Prism::Visitor
      attr_reader :names

      def self.in(nodes) = new.tap { |visitor| nodes.compact.each { |node| node.accept(visitor) } }.names.uniq

      def initialize
        super
        @names = []
      end

      def visit_call_node(node)
        @names << node.name.to_s if node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
        @names << "shared #{RspecCall.text_of(node.arguments.arguments.first)}" if RspecCall.inclusion?(node)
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

    class << self
      # nil when the call defines nothing.
      def from_call(source, node)
        return unless node.receiver.nil?

        name = node.name.to_s
        if node.block && (LET.match?(name) || SUBJECTS.include?(name)) then value(source, node, SUBJECTS.include?(name))
        elsif HOOKS.include?(name) then hook(source, node, name, [node.arguments, node.block])
        elsif name == "include_context"
          hook(source, node, node.slice.lines.first.chomp.sub(/\s+do\z/, ""), [node])
        end
      end

      # What decides how often the examples in a loop, a condition or a method
      # that defines examples are run.
      def around(source, node, calls)
        case node
        when Prism::CallNode
          hook(source, node, node.name, [node.receiver, node.arguments, node.block.parameters], "the `%s` around it")
        when Prism::DefNode
          hook(source, node, node.name, [node.parameters, *calls], "the calls of `%s`")
        else
          word = node.is_a?(Prism::UnlessNode) ? "unless" : "if"
          hook(source, node, word, [node.predicate], "the `%s` around it")
        end
      end

      private

      def hook(source, node, name, parts, label = "`%s`")
        new(source: source, label: format(label, name), node: node, parts: parts, hook: name.to_s)
      end

      def value(source, node, subject)
        first = node.arguments&.arguments&.first
        name = first.unescaped if first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
        label = subject ? "subject" : "let"
        label += "(:#{name})" if name
        new(source: source, label: "`#{label}`", names: [name, ("subject" if subject)].compact, node: node,
            parts: [node.block], eager: node.name.end_with?("!"))
      end
    end

    attr_reader :label, :names, :parts, :hook

    def initialize(source:, label:, node:, names: [], parts: [node], hook: nil, eager: false)
      @source = source
      @label = label
      @names = names
      @node = node
      @parts = parts
      @hook = hook
      @eager = eager
    end

    # Whether it affects every example in its group, used by name or not.
    def applies_to_all? = !hook.nil? || @eager

    def line = @node.location.start_line

    def column = @node.location.start_column + 1

    def text
      @text ||= parts.compact.map do |part|
        part.is_a?(Prism::BlockNode) ? @source.inside(part) : @source.text(part)
      end.join("\n")
    end

    def assertions = @assertions ||= parts.compact.sum { |part| AssertionCounter.count(part) }

    # What it depends on in turn.
    def uses = @uses ||= Names.in(parts)

    # Skips every example it applies to.
    def skips? = !hook.nil? && !hook.include?("after") && node_block_skips?

    private

    def node_block_skips?
      case @node
      when Prism::CallNode then hook == "each" ? empty?(@node.receiver) : RspecCall.skip_statement?(@node.block)
      when Prism::IfNode, Prism::UnlessNode then AssertionCounter.never?(@node)
      else false
      end
    end

    # `[].each`, which runs the examples inside it for nothing.
    def empty?(receiver) = receiver.is_a?(Prism::ArrayNode) && receiver.elements.empty?
  end
end

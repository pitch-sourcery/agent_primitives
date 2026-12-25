# frozen_string_literal: true

require_relative "definition"

module SpecGuard
  # Finds the definitions directly in a group or a file, but not in the groups and
  # examples inside it. A statement that defines no name counts for every example,
  # because it could do anything.
  class DefinitionReader < Prism::Visitor
    VALUES = /\A(?:let(?:!|_|\z)|subject!?\z)/
    HOOKS = %w[before after around prepend_before append_before prepend_after append_after before_all].freeze
    # A hook with anything else in its brackets runs only for some examples.
    HOOK_SCOPES = %w[each example all context].freeze
    # These define a method under the name in their first argument.
    DEFINERS = %w[define_method matcher define alias_method alias_matcher define_negated_matcher].freeze
    # These change nothing for the examples that are there.
    HARMLESS = /\A(?:require|require_relative|private|public|pending|skip|it_\w+)\z/

    # The statements that give something a name, or may.
    NAMED = [Prism::CallNode, Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode,
             Prism::ConstantPathWriteNode, Prism::LocalVariableWriteNode].freeze

    attr_reader :definitions

    # `macros` are the methods that define examples, so a call of one is growth.
    def self.read(source, node, macros: [])
      reader = new(source, macros)
      node&.accept(reader)
      reader.definitions
    end

    def initialize(source, macros)
      super()
      @macros = macros
      @source = source
      @definitions = []
    end

    def visit_statements_node(node)
      node.body.each do |statement|
        NAMED.include?(statement.class) ? statement.accept(self) : other(statement, first_line(statement))
      end
    end

    def visit_call_node(node)
      call = RspecCall.from(node)
      return shared(call) if call

      name = literal(node) if DEFINERS.include?(node.name.to_s)
      if name then add("`#{name}`", node, [node], names: [name])
      elsif node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode) then own(node, node.name.to_s)
      else other(node, title(node))
      end
    end

    def visit_def_node(node)
      add("the method `#{node.name}`", node, [node.parameters, node.body], names: [node.name.to_s], body: node.body)
    end

    # A class or module may be one from the app, opened again.
    def visit_class_node(node)
      constant("the class ", node.constant_path, node, [node.superclass, node.body], always: true)
    end

    def visit_module_node(node) = constant("the module ", node.constant_path, node, [node.body], always: true)

    def visit_constant_path_write_node(node) = constant("", node.target, node, [node.value])

    def visit_constant_write_node(node)
      add("`#{node.name}`", node, [node.value], names: [node.name.to_s], cases: Surroundings.size(node.value))
    end

    def visit_local_variable_write_node(node) = add("`#{node.name}`", node, [node.value], names: ["=#{node.name}"])

    private

    def own(node, name)
      case name
      when HARMLESS, *@macros then nil
      when VALUES then value(name[/\A(?:let|subject)/], node)
      when *HOOKS then hook(name, node)
      else other(node, title(node))
      end
    end

    def title(node)
      return first_line(node).sub(/\s+do\z/, "") if node.name == :include_context

      node.receiver.is_a?(Prism::ConstantReadNode) ? "#{node.receiver.slice}.#{node.name}" : node.name.to_s
    end

    def first_line(node) = node.slice[/.*/].strip

    # A wrapper around examples counts only for those inside it, but what it
    # defines is there for the whole group.
    def other(node, label)
      return visit_child_nodes(node) if RspecCall.in?(node)

      add("`#{label}`", node, [node], always: true, conditional: jumps?(node))
    end

    # `next if …`, which leaves out the examples after it.
    def jumps?(node)
      return false unless node.is_a?(Prism::IfNode) || node.is_a?(Prism::UnlessNode)

      node.statements&.body.to_a.any? { |statement| Reach.jump?(statement) }
    end

    def value(kind, node)
      name = literal(node)
      add("`#{kind}#{"(:#{name})" if name}`", node, [node.block],
          names: [name, ("subject" if kind == "subject")].compact, body: node.block, always: node.name.end_with?("!"))
    end

    def hook(name, node)
      scopes = node.arguments&.arguments.to_a
      idle = scopes.any? { |scope| !HOOK_SCOPES.include?(RspecCall.text_of(scope)) }
      add("`#{name}`", node, [node.arguments, node.block],
          always: true, idle: idle, body: node.block,
          never: name == "around" && !idle && unused_parameter?(node.block))
    end

    # An `around` that does nothing with its example never runs it.
    def unused_parameter?(block)
      return false unless block.is_a?(Prism::BlockNode) && block.parameters.is_a?(Prism::BlockParametersNode)

      name = block.parameters.parameters&.requireds&.first
      name.is_a?(Prism::RequiredParameterNode) && !Names.in([block.body]).include?("=#{name.name}")
    end

    # A constant in a namespace is found by the first part of its name, which is
    # what code that uses it has to say.
    def constant(kind, path, node, parts, **)
      add("#{kind}`#{path.slice}`", node, parts, **, names: [path.slice.delete_prefix("::").split("::").first])
    end

    def shared(call)
      return unless call.shared?

      # With metadata, it can apply to groups that do not name it.
      add("the shared group “#{call.description}”", call.node, [call.block],
          names: ["shared #{call.description}"], always: call.metadata.any?)
    end

    def literal(node)
      first = node.arguments&.arguments&.first
      first.unescaped if first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
    end

    def add(label, node, parts, **)
      @definitions << Definition.new(source: @source, label: label, node: node, parts: parts, **)
    end
  end
end

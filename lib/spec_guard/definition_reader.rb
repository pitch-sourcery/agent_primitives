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
    HARMLESS = %w[require require_relative pending skip].freeze
    # These only change who can call the methods after them, or in their brackets.
    VISIBILITY = %w[private public protected module_function].freeze
    # What an `around` can ask its example without running it.
    READERS = %w[metadata description full_description id location location_rerun_argument file_path example_group
                 example_group_instance exception execution_result pending pending? skip skipped? reporter clock
                 inspect_output inspect to_s class is_a? nil? respond_to? object_id == ! []].freeze

    # The statements that give something a name, or may.
    NAMED = [Prism::CallNode, Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode,
             Prism::ConstantPathWriteNode, Prism::LocalVariableWriteNode].freeze

    attr_reader :definitions

    # `macros` holds the methods of the file. The value is true for one that only
    # defines examples, so that another call of it is only growth. `shared` gives the
    # definitions of the shared group that a call names, or nil when it is not here.
    def self.read(source, node, macros: {}, shared: ->(_call) {})
      reader = new(source, macros, shared)
      node&.accept(reader)
      reader.definitions
    end

    def initialize(source, macros, shared)
      super()
      @shared = shared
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
      return merge(node) if Inclusion.merged?(node)

      call = RspecCall.from(node)
      return shared(call) if call

      name = literal(node) if DEFINERS.include?(node.name.to_s)
      if name then add("`#{name}`", node, [node], names: [name])
      elsif node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode) then own(node, node.name.to_s)
      else other(node, title(node))
      end
    end

    def visit_def_node(node) = method(node, names: [node.name.to_s])

    def visit_class_node(node) = container("the class", node, [node.superclass])

    def visit_module_node(node) = container("the module", node, [])

    # A constant in a namespace is found by the first part of its name, which is
    # what code that uses it has to say.
    def visit_constant_path_write_node(node)
      add("`#{node.target.slice}`", node, [node.value], names: [first_part(node.target)])
    end

    def visit_constant_write_node(node) = add("`#{node.name}`", node, [node.value], names: [node.name.to_s])

    def visit_local_variable_write_node(node) = add("`#{node.name}`", node, [node.value], names: ["=#{node.name}"])

    private

    # `include_context` and `include_examples` bring in what the group defines.
    def merge(node)
      found = @shared.call(node)
      return add("`#{first_line(node).sub(/\s+do\z/, '')}`", node, [node], always: true) if found.nil?

      @definitions.concat(found)
      node.block&.accept(self)
      options = node.arguments.arguments.drop(1)
      add("the options of `#{node.name}`", node, options, always: true) if found.any? && options.any?
    end

    def own(node, name)
      case name
      when *HARMLESS then nil
      when *VISIBILITY then node.arguments&.arguments.to_a.grep(Prism::DefNode).each { |method| method.accept(self) }
      when VALUES then value(name[/\A(?:let|subject)/], node)
      when *HOOKS then hook(name, node)
      else other(node, title(node)) unless growth?(name)
      end
    end

    # A method that only defines examples, here or by its name in another file.
    def growth?(name) = @macros.fetch(name) { name.start_with?("it_") }

    def title(node)
      node.receiver.is_a?(Prism::ConstantReadNode) ? "#{node.receiver.slice}.#{node.name}" : node.name.to_s
    end

    def first_line(node) = node.slice[/.*/].strip

    # A wrapper around examples counts only for those inside it, but what it
    # defines is there for the whole group.
    def other(node, label)
      return inside(node) if RspecCall.in?(node)

      add("`#{label}`", node, [node], always: true, body: node, runs: Reach.jumps?(node) ? nil : true)
    end

    # Brackets are part of an expression, such as `(1..3).each`.
    def inside(node)
      node.compact_child_nodes.grep_v(Prism::ParenthesesNode).each do |child|
        child.is_a?(Prism::StatementsNode) ? child.accept(self) : inside(child)
      end
    end

    def method(node, **)
      add("the method `#{node.name}`", node, [node.parameters, node.body], body: node.body, **)
    end

    # A class or module may be one from the app, opened again, so everything in it
    # counts. Its methods stand apart, because most examples do not call them all.
    def container(kind, node, parts)
      body = node.body.is_a?(Prism::StatementsNode) ? node.body.body : [node.body]
      methods, rest = body.partition { |part| part.is_a?(Prism::DefNode) }
      add("#{kind} `#{node.constant_path.slice}`", node, parts + rest, names: [first_part(node.constant_path)],
                                                                       always: true)
      methods.each do |part|
        method(part, names: [part.name.to_s, ".#{part.name}"], always: true,
                     apart: node.is_a?(Prism::ClassNode))
      end
    end

    def first_part(path) = path.slice.delete_prefix("::").split("::").first

    def value(kind, node)
      name = literal(node)
      add("`#{kind}#{"(:#{name})" if name}`", node, [node.block],
          names: [name, ("subject" if kind == "subject")].compact, body: node.block, always: node.name.end_with?("!"))
    end

    def hook(name, node)
      scopes = node.arguments&.arguments.to_a
      idle = scopes.any? { |scope| !HOOK_SCOPES.include?(RspecCall.text_of(scope)) }
      add("`#{name}`", node, [node.arguments, node.block],
          always: true, idle: idle, body: node.block, runs: name != "around" || idle || runs?(node.block))
    end

    # Whether an `around` runs its example: true, false, or nil for only sometimes.
    def runs?(block)
      return true unless block.is_a?(Prism::BlockNode)

      example = example_name(block)
      return true if example.nil?

      names = Names.in([block.body])
      # Code that asks for its `binding` can reach the example without its name.
      return true if names.include?("binding")
      return false unless mentions?(names, example)

      mentions?(Certain.in([block.body], blocks: true), example) || nil
    end

    # What the block calls its example, or nil when that is not clear.
    def example_name(block)
      case block.parameters
      when Prism::BlockParametersNode
        first = block.parameters.parameters&.requireds&.first
        "=#{first.name}" if first.is_a?(Prism::RequiredParameterNode)
      when Prism::NumberedParametersNode then "=_1"
      else "=it"
      end
    end

    # Whether the example is run or handed on, and not only asked for its name.
    def mentions?(names, example)
      asked = names.count { |name| name.start_with?("#{example}.") && READERS.include?(name.split(".").last) }
      names.count(example) > asked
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

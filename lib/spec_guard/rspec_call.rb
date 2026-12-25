# frozen_string_literal: true

require "prism"

module SpecGuard
  # One call that defines an example or a group, read from the syntax tree:
  # `it "refuses an overdraft", guard: true do`.
  class RspecCall
    # Both name a clause. Only `guard` can also be `true`, for an example with no
    # written clause.
    TAGS = %w[guard intent].freeze

    PREFIXES = ["", "f", "x"].freeze
    EXAMPLES = %w[it specify example scenario its].product(PREFIXES).map { |name, prefix| prefix + name }.freeze
    SHARED = %w[shared_examples shared_examples_for shared_context].freeze
    GROUPS = [*%w[describe context feature].product(PREFIXES).map { |name, prefix| prefix + name }, *SHARED].freeze
    # These define an example only with a block. Without one they are the calls
    # that skip the example around them.
    BLOCK_EXAMPLES = %w[pending skip focus].freeze

    # These stand for every example of a shared group, so losing one counts. Their
    # options go to the shared group and hold no tags.
    INCLUSIONS = %w[it_behaves_like it_should_behave_like include_examples].freeze

    # One tag in the metadata. `node` is what an edit replaces, and `value` is nil
    # for a bare `:guard`.
    Tag = Data.define(:node, :key, :value) do
      def on? = key == "guard" && (value.nil? || value.is_a?(Prism::TrueNode))
      def off? = value.is_a?(Prism::FalseNode) || value.is_a?(Prism::NilNode)
    end

    attr_reader :node, :kind

    # nil when the call defines neither an example nor a group.
    def self.from(node)
      kind = kind_of(node)
      kind && new(node, kind)
    end

    def self.kind_of(node)
      return unless node.receiver.nil? || node.receiver.slice == "RSpec"

      name = node.name.to_s
      block = node.block.is_a?(Prism::BlockNode)
      return :group if block && GROUPS.include?(name)

      # Without a block these need a name: a bare `example` is something else.
      named = node.arguments && [*INCLUSIONS, *EXAMPLES].include?(name)
      :example if named || (block && [*EXAMPLES, *BLOCK_EXAMPLES].include?(name))
    end
    private_class_method :kind_of

    SKIPS = %w[skip pending].freeze

    LITERALS = [Prism::TrueNode, Prism::StringNode, Prism::InterpolatedStringNode, Prism::SymbolNode,
                Prism::IntegerNode, Prism::ArrayNode, Prism::HashNode].freeze

    # These take a block that need not run.
    LAZY = %w[lambda proc expect].freeze

    # An unconditional `skip` or `pending` in a block. One behind an `if` still
    # lets the example run somewhere.
    def self.skip_statement?(node)
      case node
      when Prism::BlockNode then skip_statement?(node.body)
      when Prism::StatementsNode then node.body.any? { |statement| skip_statement?(statement) }
      when Prism::BeginNode then skip_statement?(node.statements)
      when Prism::IfNode, Prism::UnlessNode then always?(node) && skip_statement?(node.statements)
      when Prism::CallNode then skip_call?(node)
      end || false
    end

    def self.always?(node)
      node.is_a?(Prism::IfNode) ? node.predicate.is_a?(Prism::TrueNode) : node.predicate.is_a?(Prism::FalseNode)
    end
    private_class_method :always?

    def self.skip_call?(node)
      return false unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
      return true if SKIPS.include?(node.name.to_s)

      node.block.is_a?(Prism::BlockNode) && !LAZY.include?(node.name.to_s) && skip_statement?(node.block)
    end
    private_class_method :skip_call?

    # Whether a call runs the examples or the setup of a shared group.
    def self.inclusion?(node) = [*INCLUSIONS, "include_context"].include?(node.name.to_s) && !node.arguments.nil?

    # What a first argument says, or its source when that is only known at run time.
    def self.text_of(argument)
      case argument
      when nil, Prism::KeywordHashNode then nil
      when Prism::StringNode, Prism::SymbolNode then argument.unescaped
      when Prism::InterpolatedStringNode
        argument.parts.map { |part| part.is_a?(Prism::StringNode) ? part.unescaped : part.slice }.join
      else argument.slice
      end
    end

    def initialize(node, kind)
      @node = node
      @kind = kind
    end

    def group? = kind == :group

    def example? = kind == :example

    def shared? = SHARED.include?(name)

    # Named by a string or symbol, with no metadata.
    def plain?
      arguments.one? && [Prism::StringNode, Prism::SymbolNode].include?(arguments.first.class)
    end

    def inclusion? = INCLUSIONS.include?(name)

    def name = node.name.to_s

    def line = node.location.start_line

    def block = node.block

    def description
      return "#{name.tr('_', ' ')} #{arguments.first.slice}" if inclusion?

      self.class.text_of(arguments.first)&.then { |text| text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub }
    end

    def tags
      return [] if inclusion?

      @tags ||= pairs.filter_map do |pair|
        Tag.new(node: pair, key: key(pair), value: pair.value) if TAGS.include?(key(pair))
      end +
                flags.filter_map do |flag|
                  Tag.new(node: flag, key: flag.unescaped, value: nil) if TAGS.include?(flag.unescaped)
                end
    end

    # true or false when this call says so itself, nil when it leaves the
    # question to the groups around it.
    def guard
      return true if tags.any?(&:on?)

      false if tags.any? && tags.all?(&:off?)
    end

    # Every value a tag names a clause with, as [text, tag] pairs. Text that is
    # not a clause is still returned, for the caller to report.
    def clause_values
      tags.flat_map do |tag|
        next [] if tag.on? || tag.off?

        texts(tag.value || tag.node).map { |text| [text, tag] }
      end
    end

    # Skipped by its name, its metadata, a missing block or its body.
    def skipped?
      return false if inclusion?

      name.start_with?("x") || skip?(name) || block.nil? || skip_metadata? || self.class.skip_statement?(block)
    end

    # Named, but with no code to run yet.
    def unwritten? = example? && !inclusion? && (block.nil? || (block.is_a?(Prism::BlockNode) && block.body.nil?))

    # The arguments that are part of what the example says, tags left out.
    def untagged_arguments
      arguments.flat_map { |argument| options.include?(argument) ? argument.elements : [argument] } - tags.map(&:node)
    end

    private

    def arguments = node.arguments&.arguments || []

    # RSpec reads the first argument as the description, even when it is a symbol.
    def flags = arguments.drop(1).grep(Prism::SymbolNode)

    # The metadata, with or without its own braces.
    def options = arguments.select { |argument| argument.is_a?(Prism::KeywordHashNode) || braces?(argument) }

    def braces?(argument) = argument.is_a?(Prism::HashNode) && argument.equal?(arguments.drop(1).last)

    def pairs = options.flat_map(&:elements).grep(Prism::AssocNode)

    def key(pair) = pair.key.is_a?(Prism::SymbolNode) ? pair.key.unescaped : nil

    # Nothing here is run, so an expression comes back as its source, which names
    # no clause.
    def texts(value)
      case value
      when Prism::StringNode, Prism::SymbolNode then [value.unescaped]
      when Prism::ArrayNode then value.elements.flat_map { |element| texts(element) }
      else [value.slice]
      end
    end

    def skip?(name) = SKIPS.include?(name)

    # `skip: true` or `skip: "why"`, and `if: false`, which leaves it out. An
    # expression may still let it run.
    def skip_metadata?
      flags.any? { |flag| skip?(flag.unescaped) } || pairs.any? do |pair|
        case key(pair)
        when "skip", "pending", "unless" then fixed?(pair.value)
        when "if" then pair.value.is_a?(Prism::FalseNode) || pair.value.is_a?(Prism::NilNode)
        end
      end
    end

    def fixed?(value)
      LITERALS.include?(value.class)
    end
  end
end

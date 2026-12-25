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
    GROUPS = %w[describe context feature].product(PREFIXES).map { |name, prefix| prefix + name }
                                         .push("shared_examples", "shared_examples_for", "shared_context").freeze
    # These define an example only with a block. Without one they are the calls
    # that skip the example around them.
    BLOCK_EXAMPLES = %w[pending skip focus].freeze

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
      if node.block.is_a?(Prism::BlockNode)
        GROUPS.include?(name) ? :group : (:example if (EXAMPLES + BLOCK_EXAMPLES).include?(name))
      elsif node.arguments && EXAMPLES.include?(name)
        :example
      end
    end
    private_class_method :kind_of

    def initialize(node, kind)
      @node = node
      @kind = kind
    end

    def group? = kind == :group

    def example? = kind == :example

    def name = node.name.to_s

    def line = node.location.start_line

    def block = node.block

    def description
      case (first = arguments.first)
      when nil, Prism::KeywordHashNode then nil
      when Prism::StringNode then first.unescaped
      when Prism::InterpolatedStringNode
        first.parts.map { |part| part.is_a?(Prism::StringNode) ? part.unescaped : part.slice }.join
      else first.slice
      end
    end

    def tags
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
      name.start_with?("x") || skip?(name) || block.nil? || skip_metadata? || (example? && skip_statement?)
    end

    # Named, but with no code to run yet.
    def unwritten? = example? && (block.nil? || (block.is_a?(Prism::BlockNode) && block.body.nil?))

    # The arguments that are part of what the example says, tags left out.
    def untagged_arguments
      arguments.flat_map { |argument| argument.is_a?(Prism::KeywordHashNode) ? argument.elements : [argument] } -
        tags.map(&:node)
    end

    private

    def arguments = node.arguments&.arguments || []

    # RSpec reads the first argument as the description, even when it is a symbol.
    def flags = arguments.drop(1).grep(Prism::SymbolNode)

    def pairs
      arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocNode)
    end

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

    def skip?(name) = %w[skip pending].include?(name)

    # `skip: true` or `skip: "why"`. An expression may still let it run.
    def skip_metadata?
      flags.any? { |flag| skip?(flag.unescaped) } || pairs.any? { |pair| skip?(key(pair)) && fixed?(pair.value) }
    end

    def fixed?(value)
      [Prism::TrueNode, Prism::StringNode, Prism::InterpolatedStringNode, Prism::SymbolNode].include?(value.class)
    end

    # An unconditional `skip` or `pending` in the body. One behind an `if` still
    # lets the example run somewhere.
    def skip_statement?
      statements = block&.body
      return false unless statements.is_a?(Prism::StatementsNode)

      statements.body.any? { |item| item.is_a?(Prism::CallNode) && item.receiver.nil? && skip?(item.name.to_s) }
    end
  end
end

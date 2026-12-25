# frozen_string_literal: true

require "prism"
require_relative "inclusion"
require_relative "reach"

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
    GROUPS = [*%w[describe context feature].product(PREFIXES).map { |name, prefix| prefix + name }, "example_group",
              *SHARED].freeze
    # These define an example only with a block. Without one they are the calls
    # that skip the example around them.
    BLOCK_EXAMPLES = %w[pending skip focus].freeze

    FOCUSED = ["focus", *[*EXAMPLES, *GROUPS].grep(/\Af(?!eature)/)].freeze

    # What can stand before the call.
    RECEIVERS = [nil, "self", "RSpec", "::RSpec"].freeze

    NAMED = [Prism::StringNode, Prism::SymbolNode].freeze

    # What can be only the name of a group.
    NAMES = [*NAMED, Prism::InterpolatedStringNode, Prism::KeywordHashNode, NilClass].freeze

    # The options that can leave an example out.
    CONDITIONS = [*Reach::SKIPS, "if", "unless"].freeze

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
      return unless RECEIVERS.include?(node.receiver&.slice) || on_variable?(node)

      name = node.name.to_s
      if node.block.is_a?(Prism::BlockNode)
        return :group if GROUPS.include?(name)
        return :example if [*EXAMPLES, *BLOCK_EXAMPLES].include?(name)
      end
      # Without a block it needs a name: a bare `example` is something else.
      :example if node.arguments && [*Inclusion::EXAMPLES, *EXAMPLES].include?(name)
    end
    private_class_method :kind_of

    # `base.it "…" do`, as in the `extended` method of a module.
    def self.on_variable?(node)
      node.receiver.is_a?(Prism::LocalVariableReadNode) && node.block.is_a?(Prism::BlockNode) &&
        NAMED.include?(node.arguments&.arguments&.first.class)
    end
    private_class_method :on_variable?

    # Finds out whether a piece of code defines examples.
    class Finder < Prism::Visitor
      attr_reader :found

      def visit_call_node(node) = RspecCall.from(node) ? @found = true : super
    end
    private_constant :Finder

    def self.in?(node) = Finder.new.tap { |finder| node.accept(finder) }.found || false

    # What a first argument says, or its source when that is only known at run time.
    def self.text_of(argument)
      case argument
      when nil, Prism::KeywordHashNode then nil
      when *NAMED then argument.unescaped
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
    def plain? = arguments.one? && NAMED.include?(arguments.first.class)

    def inclusion? = Inclusion::EXAMPLES.include?(name)

    def name = node.name.to_s

    def line = node.location.start_line

    def block = node.block

    # The code in the block, or nil.
    def body = (block.body if block.is_a?(Prism::BlockNode))

    def description
      return "#{name.tr('_', ' ')} #{arguments.first.slice}" if inclusion?

      self.class.text_of(arguments.first)&.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)&.scrub
    end

    def tags
      return [] if inclusion?

      @tags ||= [*pairs.map { |pair| Tag.new(node: pair, key: key(pair), value: pair.value) },
                 *flags.map { |flag| Tag.new(node: flag, key: flag.unescaped, value: nil) }]
                .select { |tag| TAGS.include?(tag.key) }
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

    # Whether each option leaves the example out: true, false, or nil when that is
    # only known at run time. An option on an example or an inner group replaces the
    # same one further out. A group can also take back the skip in its own name.
    def left_out
      return {} if inclusion?

      flagged = (flags.map(&:unescaped) & Reach::SKIPS).to_h { |flag| [flag, true] }
      options = pairs.select { |pair| CONDITIONS.include?(key(pair)) }
                     .to_h { |pair| [key(pair), Reach.truth(pair.value, negate: key(pair) == "if")] }
      group? ? { **named_out, **flagged, **options } : { **flagged, **options, **named_out }
    end

    # Skipped by its name, its metadata or a missing block, whatever its code says.
    def skipped? = left_out.value?(true)

    # Skipped when the metadata says so at run time.
    def conditional? = left_out.value?(nil)

    # Marked so that RSpec can run it without the rest.
    def focused?
      return false if inclusion?

      FOCUSED.include?(name) || flags.any? { |flag| flag.unescaped == "focus" } ||
        pairs.any? { |pair| key(pair) == "focus" && Reach.truth(pair.value) != false }
    end

    # Named, but with no code to run yet.
    def unwritten? = example? && !inclusion? && (block.nil? || (block.is_a?(Prism::BlockNode) && body.nil?))

    # The arguments that are part of what the example says, tags left out.
    def untagged_arguments
      arguments.flat_map { |argument| options.include?(argument) ? argument.elements : [argument] } - tags.map(&:node)
    end

    # What a group is about, such as a class, or nil when it only has a name.
    def described
      first = arguments.first
      first unless NAMES.include?(first.class) || shared?
    end

    # The flags and options, tags left out.
    def metadata = [*flags, *options.flat_map(&:elements)] - tags.map(&:node)

    private

    def arguments = node.arguments&.arguments || []

    # RSpec reads the first argument as the description, even when it is a symbol.
    def flags = arguments.drop(1).grep(Prism::SymbolNode)

    # The metadata, with or without its own braces.
    def options = arguments.select { |argument| argument.is_a?(Prism::KeywordHashNode) || braces?(argument) }

    def braces?(argument) = argument.is_a?(Prism::HashNode) && argument.equal?(arguments.drop(1).last)

    def pairs = options.flat_map(&:elements).grep(Prism::AssocNode)

    def key(pair) = NAMED.include?(pair.key.class) ? pair.key.unescaped : nil

    # Nothing here is run, so an expression comes back as its source, which names
    # no clause.
    def texts(value)
      case value
      when *NAMED then [value.unescaped]
      when Prism::ArrayNode then value.elements.flat_map { |element| texts(element) }
      else [value.slice]
      end
    end

    # What the name of the call, or a missing block, does by itself.
    def named_out
      name.start_with?("x") || Reach::SKIPS.include?(name) || block.nil? ? { "skip" => true } : {}
    end
  end
end

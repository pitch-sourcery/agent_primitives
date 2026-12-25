# frozen_string_literal: true

require_relative "source"
require_relative "rspec_call"
require_relative "example"
require_relative "example_reader"

module SpecGuard
  # One spec file: its examples, and the tags on them.
  #
  # Read with Prism and never run, so the reports need no database and no Rails.
  class SpecFile
    # A tag that names a clause. `group` is the method it sits on when that is a
    # group instead of an example.
    Tag = Data.define(:reference, :path, :line, :column, :group) do
      def misplaced? = !group.nil?
    end

    # Collects every call, and the names of the methods that define examples.
    class Index < Prism::Visitor
      attr_reader :calls, :macros

      def initialize
        super
        @calls = []
        @macros = []
      end

      def visit_call_node(node)
        @calls << node
        super
      end

      def visit_def_node(node)
        @macros << node.name.to_s if RspecCall.in?(node)
        super
      end
    end

    attr_reader :path, :examples, :tags, :findings, :calls, :content

    def initialize(path, content)
      @path = path
      @content = content
      @source = Source.new(content)
      @examples = []
      @tags = []
      @findings = []
      @calls = []
      @definitions = {}.compare_by_identity
      @index = Index.new.tap { |index| @source.root.accept(index) }
      @surroundings = Surroundings.new(@source, @index.calls)
      @source.root.accept(ExampleReader.new(@surroundings) { |call, scopes| read(call, scopes) })
      invalid unless valid?
    end

    def valid? = @source.valid?

    # Whether something in the file runs the shared group with this name.
    def includes?(group)
      examples.any? { |example| example.includes?(group) } ||
        @index.calls.any? { |node| RspecCall.from(node).nil? && Inclusion.of?(node, group) }
    end

    private

    def read(call, scopes)
      @calls << call
      references = read_tags(call)
      return unless call.example?

      setup = Setup.new(call.node, [@source.root, *scopes].reverse.map { |scope| definitions(scope) })
      @examples << Example.new(path: path, source: @source, call: call, groups: scopes.grep(RspecCall),
                               references: references, setup: setup)
    end

    def definitions(scope)
      @definitions[scope] ||=
        case scope
        when Definition then [scope]
        when RspecCall then directly_in(scope.block.body) + @surroundings.group(scope)
        else directly_in(scope.statements)
        end
    end

    def directly_in(node) = DefinitionReader.read(@source, node, macros: @index.macros)

    def read_tags(call)
      call.clause_values.filter_map do |text, tag|
        location = tag.node.location
        position = { path: path, line: location.start_line, column: location.start_column + 1 }
        reference = Reference.parse(text)
        next malformed(text, position) if reference.nil?

        @tags << Tag.new(reference: reference, group: call.group? ? call.name : nil, **position)
        misplaced(@tags.last, position) if call.group?
        reference
      end
    end

    def invalid
      @findings << Finding.new(severity: :error, path: path, line: @source.error_line, code: "spec/invalid",
                               message: "this file is not valid Ruby, so its examples cannot be read in full")
    end

    def malformed(text, position)
      @findings << Finding.new(severity: :error, code: "tag/malformed", **position,
                               message: "tag #{text.inspect} is not `<capability>#I<n>` or `guard: true`")
      nil
    end

    def misplaced(tag, position)
      @findings << Finding.new(severity: :error, code: "tag/misplaced", **position,
                               message: "tag \"#{tag.reference}\" is on `#{tag.group}`: tag the example that proves " \
                                        "the clause, or the tag outlives the example it stood for")
    end
  end
end

# frozen_string_literal: true

require_relative "source"
require_relative "rspec_call"
require_relative "example"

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

    # Collects the calls that define examples and groups, each with the scopes
    # around it: groups, loops, conditions and methods, outermost first. It does not look
    # for examples inside an example.
    class Reader < Prism::Visitor
      def initialize(&block)
        super()
        @found = block
        @scopes = []
      end

      def visit_call_node(node)
        call = RspecCall.from(node)
        return node.block.is_a?(Prism::BlockNode) ? within(node) { super } : super if call.nil?

        @found.call(call, @scopes.dup)
        within(call) { super } if call.group?
      end

      def visit_if_node(node) = within(node) { super }

      def visit_unless_node(node) = within(node) { super }

      # A method that defines examples: they run once for each call of it.
      def visit_def_node(node) = within(node) { super }

      private

      def within(scope)
        @scopes.push(scope)
        yield
        @scopes.pop
      end
    end

    # Collects the calls of one method.
    class Calls < Prism::Visitor
      attr_reader :found

      def initialize(name)
        super()
        @name = name
        @found = []
      end

      def visit_call_node(node)
        @found << node if node.name == @name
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
      @source.root.accept(Reader.new { |call, scopes| read(call, scopes) })
      invalid unless valid?
    end

    def valid? = @source.valid?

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
        when RspecCall then Definition::Reader.read(@source, scope.block.body)
        when Prism::ProgramNode then Definition::Reader.read(@source, scope.statements)
        else [Definition.around(@source, scope, (calls_of(scope.name) if scope.is_a?(Prism::DefNode)))]
        end
    end

    def calls_of(name)
      Calls.new(name).tap { |visitor| @source.root.accept(visitor) }.found
    end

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

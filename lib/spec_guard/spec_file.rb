# frozen_string_literal: true

require_relative "source"
require_relative "rspec_call"
require_relative "example"
require_relative "example_reader"
require_relative "shared_uses"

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

    attr_reader :path, :examples, :tags, :findings, :calls, :content

    def initialize(path, content)
      @path = path
      @content = content
      @source = Source.new(content)
      @examples = []
      @tags = []
      @findings = []
      @calls = []
      @scopes = {}.compare_by_identity
      @index, lists = [FileIndex, Lists].map { |reader| reader.new.tap { |visitor| @source.root.accept(visitor) } }
      @surroundings = Surroundings.new(@source, @index, lists)
      @shared_uses = SharedUses.new(@source, @index, @examples)
      @merged = {}.compare_by_identity
      @source.root.accept(ExampleReader.new(@surroundings) { |call, scopes| read(call, scopes) })
      invalid unless valid?
    end

    def valid? = @source.valid?

    # The calls that run the shared group with this name.
    def uses(group)
      @index.uses(group).reject do |use|
        examples.any? { |example| example.node.equal?(use.node) && example.skipped? }
      end
    end

    private

    def read(call, scopes)
      @calls << call
      references = read_tags(call)
      return unless call.example?

      groups = scopes.grep(RspecCall)
      setup = Setup.new([call.node], [@source.root, *scopes].reverse.map { |around| scope(around) },
                        shared: groups.any?(&:shared?))
      @examples << Example.new(path: path, source: @source, call: call, groups: groups, references: references,
                               setup: setup, uses: @shared_uses)
    end

    def scope(around) = @scopes[around] ||= Setup::Scope.new(around, definitions(around))

    def definitions(around)
      case around
      when Definition then [around]
      when RspecCall then directly_in(around.body) + @surroundings.group(around)
      else directly_in(around.statements)
      end
    end

    def directly_in(node)
      DefinitionReader.read(@source, node, macros: macros, shared: ->(call) { merged(@index.shared_group(call)) })
    end

    # What a shared group defines, or nil without one. One that runs itself adds
    # nothing more.
    def merged(group)
      return if group.nil?

      @merged.fetch(group) do
        @merged[group] = []
        @merged[group] = directly_in(group.body)
      end
    end

    # The methods of the file, and whether each does nothing but define examples.
    def macros
      @macros ||= @index.methods.to_h do |node|
        [node.name.to_s, RspecCall.in?(node) && DefinitionReader.read(@source, node.body).empty?]
      end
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

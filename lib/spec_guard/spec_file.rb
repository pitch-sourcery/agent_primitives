# frozen_string_literal: true

require "digest"
require_relative "rspec_call"

module SpecGuard
  # One spec file: its examples, and the tags on them.
  #
  # Read with Prism and never run, so the reports need no database and no Rails.
  class SpecFile
    # `digest` changes when what the example does changes. Comments, blank lines,
    # indentation and the tags themselves do not count. `body` is the same without
    # the description. `guard: false` makes an example exempt.
    Example = Data.define(:path, :line, :name, :references, :guarded, :exempt, :skipped, :unwritten, :assertions,
                          :digest, :body) do
      alias_method :guarded?, :guarded
      alias_method :exempt?, :exempt
      alias_method :skipped?, :skipped
      alias_method :unwritten?, :unwritten

      # Guarded on its own account, with no written clause.
      def standalone? = guarded? && references.empty?

      def title = name || "(no description)"
    end

    # A tag that names a clause. `group` is the method it sits on when that is a
    # group instead of an example.
    Tag = Data.define(:reference, :path, :line, :column, :group) do
      def misplaced? = !group.nil?
    end

    ASSERTION = /\A(?:expect|is_expected|are_expected|assert|refute|should)(?:_|\z)/

    # Collects the calls that define examples and groups. It does not look for
    # examples inside an example.
    class Reader < Prism::Visitor
      def initialize(&block)
        super()
        @found = block
        @groups = []
      end

      def visit_call_node(node)
        call = RspecCall.from(node)
        return super if call.nil?

        @found.call(call, @groups.dup)
        return unless call.group?

        @groups.push(call)
        super
        @groups.pop
      end
    end

    # Counts the assertions under a node.
    class AssertionCounter < Prism::Visitor
      attr_reader :count

      def initialize
        super
        @count = 0
      end

      def visit_call_node(node)
        @count += 1 if ASSERTION.match?(node.name.to_s)
        super
      end
    end

    attr_reader :path, :examples, :tags, :findings, :calls

    def initialize(path, source)
      @path = path
      @source = source
      @parsed = Prism.parse(source)
      @examples = []
      @tags = []
      @findings = []
      @calls = []
      @parsed.value.accept(Reader.new { |call, groups| read(call, groups) })
    end

    def valid? = @parsed.errors.empty?

    private

    def read(call, groups)
      @calls << call
      references = read_tags(call)
      @examples << example(call, groups, references) if call.example?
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

    def example(call, groups, references)
      setting = [call, *groups.reverse].map(&:guard).find { |guard| !guard.nil? }
      Example.new(path: path, line: call.line, name: call.description, references: references.uniq,
                  guarded: references.any? || setting == true, exempt: references.empty? && setting == false,
                  skipped: [call, *groups].any?(&:skipped?), unwritten: call.unwritten?,
                  assertions: assertions(call), **digests(call))
    end

    def assertions(call)
      return 0 if call.block.nil?

      counter = AssertionCounter.new
      call.block.accept(counter)
      counter.count
    end

    def digests(call)
      body = code_lines(call).join("\n")
      { digest: Digest::SHA256.hexdigest([*call.untagged_arguments.map(&:slice), body].join("\n")),
        body: Digest::SHA256.hexdigest(body) }
    end

    # The block's code with comments, blank lines and the example's own
    # indentation removed, so moving it into a `context` changes nothing.
    def code_lines(call)
      return [] if call.block.nil?

      location = call.block.location
      code = without_comments(location.start_offset, location.end_offset)
      indent = @source.lines[call.line - 1][/\A[ \t]*/]
      code.lines(chomp: true).map { |line| line.delete_prefix(indent).rstrip }.reject(&:empty?)
    end

    def without_comments(from, to)
      kept = @source.byteslice(from...to)
      comments = @parsed.comments.map(&:location).select { |comment| comment.start_offset.between?(from, to - 1) }
      comments.reverse_each { |comment| kept.bytesplice(comment.start_offset - from, comment.length, "") }
      kept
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

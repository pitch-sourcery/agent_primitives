# frozen_string_literal: true

module SpecGuard
  class CLI
    # Prints the result of `proofs`: one line for each clause, or every example
    # when the command names a capability or a clause.
    class ProofsReport
      UNUSABLE = { unresolved: "naming no active clause", misplaced: "on a group rather than an example",
                   malformed: "not in `<capability>#I<n>` form" }.freeze

      def initialize(output, result)
        @output = output
        @result = result
      end

      def print(format:)
        return @output.json(to_h) if format == "json"
        return @output.puts(nothing) if @result.empty?

        clauses
        standalone
        misplaced
        footer
      end

      private

      def to_h
        { scope: @result.scope, base: @result.base, capabilities: @result.capabilities, clauses: @result.rows.size,
          tagged_examples: @result.tagged, unresolved_tags: @result.unusable[:unresolved],
          misplaced_tags: @result.unusable[:misplaced], malformed_tags: @result.unusable[:malformed],
          proofs: @result.rows.map(&:to_h),
          guarded: @result.standalone.map { |example| standalone_h(example) } }
      end

      def standalone_h(example)
        { path: example.path, line: example.line, description: example.name, assertions: example.assertions }
      end

      def nothing
        return "no clauses and no guarded examples" if @result.base.nil?

        "no spec file with a guarded example changed since #{@result.base[0, 12]}"
      end

      def clauses
        @result.rows.group_by(&:capability).each do |capability, rows|
          @output.puts "#{capability} (#{rows.first.status || 'no status'})"
          @result.scope ? rows.each { |row| detail(row) } : summary(rows)
          @output.puts
        end
      end

      def summary(rows)
        titles = rows.map { |row| "  #{row.clause.id}  #{Wording.one_line(row.clause.text)}" }
        width = titles.map(&:length).max
        rows.zip(titles) { |row, title| @output.puts "#{title.ljust(width)}    #{proven(row)}" }
      end

      def proven(row)
        ended = row.clause.ended
        return tally(row.tagged, row.unwritten) unless ended

        row.tagged.zero? ? ended : "#{ended} — #{Wording.count(row.tagged, 'example')} still tagged"
      end

      def tally(number, unwritten)
        text = Wording.count(number, "tagged example")
        return @output.paint(text, :red) if number.zero?

        unwritten.zero? ? text : "#{text}, #{unwritten} to write"
      end

      def detail(row)
        ended = row.clause.ended
        @output.puts
        @output.puts "  #{@output.paint(row.clause.id,
                                        :bold)}  #{Wording.one_line(row.clause.text)}#{"  [#{ended}]" if ended}"
        return @output.puts "      no evaluations" if row.files.empty?

        row.files.each { |file| coverage(file) }
      end

      def coverage(file)
        return @output.puts "      #{file.path}  (file not found)" unless file.exists

        note = "  (not in this clause's `evaluations:`)" unless file.declared
        @output.puts "      #{file.path} — #{tally(file.tagged.size, file.tagged.count(&:unwritten?))}#{note}"
        examples(file.tagged)
      end

      def standalone
        @result.standalone.group_by(&:path).each do |path, group|
          @output.puts "#{path} — #{Wording.count(group.size, 'guarded example')}"
          examples(group)
          @output.puts
        end
      end

      def examples(examples)
        lines = examples.map { |example| ":#{example.line}" }
        titles = examples.map(&:title)
        widths = [lines, titles].map { |column| column.map(&:length).max }
        examples.each_with_index do |example, index|
          @output.puts "        #{lines[index].ljust(widths[0])}  #{titles[index].ljust(widths[1])}    " \
                       "#{state(example)}"
        end
      end

      def state(example)
        return @output.paint("to write", :yellow) if example.unwritten?

        example.skipped? ? @output.paint("skipped", :yellow) : Wording.count(example.assertions, "assertion")
      end

      def misplaced
        tags = @result.rows.flat_map(&:files).flat_map(&:misplaced).uniq
        tags.each do |tag|
          @output.puts "tag proving nothing: #{tag.path}:#{tag.line} sits on `#{tag.group}`, not on an example"
        end
        @output.puts if tags.any?
      end

      def footer
        counts = [Wording.count(@result.rows.size, "clause"), tally(@result.tagged, @result.unwritten)]
        counts << Wording.count(@result.standalone.size, "other guarded example") if @result.standalone.any?
        counts << "in files changed since #{@result.base[0, 12]}" if @result.base
        @output.puts counts.join(", ")
        unusable(@result.unusable.select { |_, number| number.positive? })
      end

      def unusable(kinds)
        return if kinds.empty?

        named = kinds.map { |kind, number| "#{number} #{UNUSABLE.fetch(kind)}" }.join(", ")
        @output.puts "#{Wording.count(kinds.values.sum, 'tag')} in the suite cannot be used: #{named}. " \
                     "See `spec_guard check`"
      end
    end
  end
end

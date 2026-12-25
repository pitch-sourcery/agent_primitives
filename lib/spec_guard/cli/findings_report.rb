# frozen_string_literal: true

module SpecGuard
  class CLI
    # Prints the result of `check` and `diff`.
    class FindingsReport
      COLOURS = { error: :red, warning: :yellow, notice: :yellow }.freeze

      def initialize(output)
        @output = output
      end

      def check(result, format:)
        if format == "json"
          return @output.json(capabilities: result.capabilities, clauses: result.clauses,
                              errors: result.errors.size, unwritten: result.unwritten,
                              findings: result.findings.map(&:to_h))
        end

        findings(result.findings)
        @output.puts check_summary(result)
      end

      def diff(result, format:)
        if format == "json"
          return @output.json(base: result.base, capabilities: result.capabilities,
                              notices: result.findings.size, findings: result.findings.map(&:to_h))
        end

        findings(result.findings)
        summary = if result.clean?
                    "no guarded spec got weaker"
                  else
                    "#{Wording.count(result.findings.size,
                                     'notice')} to review"
                  end
        @output.puts "compared with #{result.base[0, 12]}: #{summary}"
      end

      private

      def check_summary(result)
        warnings = result.findings.size - result.errors.size
        counts = [Wording.count(result.capabilities, "capability", "capabilities"),
                  Wording.count(result.clauses, "clause")]
        outcome = [Wording.count(result.errors.size, "offence")]
        outcome = ["no offences"] if result.ok?
        outcome << Wording.count(warnings, "warning") if warnings.positive?
        ["#{counts.join(', ')} — #{outcome.join(', ')}", *planned(result.unwritten), *uncovered(result.standalone)]
      end

      def planned(number)
        return if number.zero?

        "still to write: #{Wording.count(number, 'planned example')} (see `spec_guard proofs`)"
      end

      def uncovered(number)
        return if number.zero?

        "not checked here: #{Wording.count(number, 'example')} with `guard: true` and no clause (see `spec_guard diff`)"
      end

      # Grouped under one header for each file.
      def findings(findings)
        findings.group_by(&:path).each do |path, group|
          @output.puts path
          width = group.map { |finding| position(finding).length }.max
          group.each { |finding| finding(finding, width) }
          @output.puts
        end
      end

      def position(finding) = "#{finding.line}:#{finding.column}"

      def finding(finding, width)
        letter = @output.paint(finding.letter, COLOURS.fetch(finding.severity))
        @output.puts "  #{position(finding).ljust(width)}   #{letter}  #{finding.message}   [#{finding.code}]"
        finding.details.each do |detail|
          text = detail.label ? "#{detail.label}:  #{Wording.excerpt(detail.text, limit: 100)}" : detail.text
          @output.puts "#{' ' * (width + 7)}#{text}"
        end
      end
    end
  end
end

# frozen_string_literal: true

module SpecGuard
  # One line of a report. `check` reports errors and warnings; `diff` reports
  # notices, which a person judges.
  #
  # `code` is the stable part, for filtering a log. Messages may be reworded.
  Finding = Data.define(:severity, :path, :line, :column, :message, :code, :details)

  class Finding # :nodoc:
    LETTERS = { error: "E", warning: "W", notice: "N" }.freeze

    # A line under the message. The text report clips labelled details; JSON
    # carries them whole.
    Detail = Data.define(:text, :label) do
      def initialize(text:, label: nil) = super
    end

    def self.sort(findings) = findings.sort_by { |finding| [finding.path, finding.line, finding.column, finding.code] }

    def initialize(severity:, path:, message:, code:, line: 1, column: 1, details: [])
      super
    end

    def error? = severity == :error

    def letter = LETTERS.fetch(severity)

    def to_h
      details.empty? ? super.except(:details) : super.merge(details: details.map(&:to_h))
    end
  end
end

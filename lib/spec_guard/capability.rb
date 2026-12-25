# frozen_string_literal: true

require "date"
require "yaml"

module SpecGuard
  # One capability doc: what a part of the app promises, as numbered clauses in
  # YAML frontmatter, and the history of the decisions behind them.
  #
  #   ---
  #   status: built
  #   intent:
  #     - id: I1
  #       clause: A reader can reply to any comment.
  #       evaluations:
  #         - spec/system/comment_threads_spec.rb
  #   ---
  #
  # A fault in the doc is a finding, not an exception, so one broken doc does not
  # hide the rest.
  class Capability
    STATUSES = %w[shaping planned built amending deprecated].freeze
    DEFAULT_STATUS = "built"
    FRONTMATTER = /\A\uFEFF?---\r?\n(?<yaml>.*?)\r?\n---(?:\r?\n|\z)/m
    CLAUSE_ID = /\A#{Reference::CLAUSE_ID}\z/
    HISTORY_HEADING = /^##\s+(?:History|Provenance)\s*$/
    HEADING = /^##\s/
    DATE = /\A\d{4}-\d{2}-\d{2}\z/
    ENTRY = /^\s*[-*]\s+(?<text>.+)$/

    # A promise. It is active until another clause supersedes it or it is retired.
    Clause = Data.define(:id, :text, :evaluations, :superseded_by, :retired_on, :line) do
      def active? = superseded_by.empty? && retired_on.nil?

      # Why the clause is no longer active, or nil.
      def ended
        return "superseded by #{superseded_by.join(', ')}" if superseded_by.any?

        "retired #{retired_on}" if retired_on
      end
    end

    attr_reader :path, :source, :status, :plan, :clauses, :history, :findings

    def initialize(path, source)
      @path = path
      @source = source
      @lines = []
      @clauses = []
      @findings = []
      @history = []
      source.valid_encoding? ? read : malformed("not valid UTF-8")
    end

    def name = File.basename(path, ".md")

    # Not built yet, so a clause can still be without proof.
    def draft? = shaping? || status == "planned"

    def shaping? = status == "shaping"

    def built? = status == "built"

    # Live, and being changed.
    def amending? = status == "amending"

    # Work is under way, so a clause may not be proven yet.
    def in_flight? = amending? || status == "planned"

    def active_clauses = clauses.select(&:active?)

    def clause(id) = clauses.find { |clause| clause.id == id }

    # What a tag calls one of the clauses.
    def reference(clause) = Reference.new(capability: name, clause_id: clause.id)

    # The first line matching the pattern, or 1.
    def line_of(pattern) = (@lines.index { |line| pattern.match?(line) } || 0) + 1

    def history_line = @lines.any?(HISTORY_HEADING) ? line_of(HISTORY_HEADING) : line_of(/^status:/)

    private

    def read
      @lines = source.lines(chomp: true)
      @history = read_history
      read_frontmatter
    end

    def read_frontmatter
      match = FRONTMATTER.match(source)
      return malformed("no YAML frontmatter") if match.nil?

      repeated = repeated_key(YAML.parse(match[:yaml]))
      if repeated
        return malformed("`#{repeated.value}:` is there twice in one place: did a merge keep both sides?",
                         repeated.start_line + 2)
      end

      data = YAML.safe_load(match[:yaml], permitted_classes: [Date])
      return malformed("frontmatter must be a mapping with an `intent:` list") unless data.is_a?(Hash)

      read_status(data)
      read_clauses(data["intent"])
    rescue Psych::Exception => e
      malformed("frontmatter is not valid YAML (#{e.message})")
    end

    # YAML keeps the last of two equal keys, so the other would go unnoticed. This
    # is what is left when a merge keeps both sides of a new clause.
    def repeated_key(node)
      mappings = node ? node.grep(Psych::Nodes::Mapping) : []
      mappings.each do |mapping|
        keys = mapping.children.each_slice(2).map(&:first).grep(Psych::Nodes::Scalar)
        repeated = (keys - keys.uniq(&:value)).first
        return repeated if repeated
      end
      nil
    end

    def read_status(data)
      @status = data.fetch("status", DEFAULT_STATUS)
      @plan = data["plan"].to_s.strip.then { |path| path unless path.empty? }
      return if STATUSES.include?(status)

      malformed("status #{status.inspect} is not one of #{STATUSES.join(', ')}", line_of(/^status:/))
    end

    def read_clauses(entries)
      unless entries.is_a?(Array) && entries.any?
        return malformed("frontmatter has no `intent:` list: a doc needs at least one clause", line_of(/^intent:/))
      end

      entries.each { |entry| read_clause(entry) }
      find_duplicate_ids
      find_dangling_supersessions
    end

    def read_clause(entry)
      return malformed("every `intent:` entry needs `id:` and `clause:`", line_of(/^intent:/)) unless entry.is_a?(Hash)

      id = entry["id"].to_s
      line = line_of(/^\s*-?\s*id:\s*["']?#{Regexp.escape(id)}["']?\s*(?:#.*)?$/)
      return malformed("clause id #{entry['id'].inspect} must look like I1, I2, …", line) unless CLAUSE_ID.match?(id)
      return malformed("clause #{id} has no `clause:` sentence", line) if entry["clause"].to_s.strip.empty?

      retired = entry["retired_on"]
      return malformed("`retired_on:` of #{id} must be a date", line) unless retired.nil? || DATE.match?(retired.to_s)

      @clauses << clause_from(entry, id, line)
    end

    def clause_from(entry, id, line)
      Clause.new(id: id, text: entry["clause"].to_s, line: line, retired_on: entry["retired_on"],
                 evaluations: Array(entry["evaluations"]).map(&:to_s),
                 superseded_by: Array(entry["superseded_by"]).map(&:to_s))
    end

    def find_duplicate_ids
      clauses.group_by(&:id).each_value do |group|
        next if group.one?

        error("clause/duplicate-id", "clause id #{group.first.id} appears #{group.size} times: an id is never reused",
              group.last.line)
      end
    end

    def find_dangling_supersessions
      ids = clauses.map(&:id)
      clauses.each do |clause|
        (clause.superseded_by - ids + (clause.superseded_by & [clause.id])).each do |missing|
          error("clause/dangling-supersession",
                "#{clause.id} is superseded by #{missing}, which is not another clause of this doc", clause.line)
        end
      end
    end

    # One entry per bullet, with the lines it runs on to. Inner whitespace is
    # squeezed, so that wrapping a line anew does not read as rewriting it.
    def read_history
      start = @lines.index { |line| HISTORY_HEADING.match?(line) }
      return [] if start.nil?

      section = @lines.drop(start + 1).take_while { |line| !HEADING.match?(line) }.reject { |line| line.strip.empty? }
      section.slice_before(ENTRY).map do |first, *rest|
        [ENTRY.match(first)&.[](:text) || first, *rest].map(&:strip).join(" ").squeeze(" ")
      end
    end

    def malformed(message, line = 1) = error("doc/malformed", message, line)

    def error(code, message, line)
      findings << Finding.new(severity: :error, path: path, line: line, message: message, code: code)
      nil
    end
  end
end

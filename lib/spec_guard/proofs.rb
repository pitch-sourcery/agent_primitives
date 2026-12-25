# frozen_string_literal: true

module SpecGuard
  # Lists the examples that prove each clause. A lookup, not a check: `check` is
  # satisfied by one tagged example in a file, so this is where you count them.
  class Proofs
    SCOPE = /\A(?<capability>#{Reference::CAPABILITY})(?:#(?<clause_id>#{Reference::CLAUSE_ID}))?\z/

    # One file that proves a clause. `declared` is false when the clause's
    # `evaluations:` does not list it.
    Coverage = Data.define(:path, :declared, :exists, :examples, :tagged, :untagged, :misplaced) do
      def to_h
        { path: path, declared: declared, exists: exists, examples: examples,
          tagged: tagged.map do |example|
            { line: example.line, description: example.name, assertions: example.assertions,
              written: !example.unwritten?, skipped: example.skipped? }
          end,
          untagged: untagged.map { |example| { line: example.line, description: example.name } },
          misplaced: misplaced.map { |tag| { line: tag.line, group: tag.group } } }
      end
    end

    # One clause, and everywhere it is proven.
    Row = Data.define(:capability, :status, :clause, :files) do
      def tagged = files.sum { |file| file.tagged.size }
      def unwritten = files.sum { |file| file.tagged.count(&:unwritten?) }

      def to_h
        { capability: capability, clause_id: clause.id, clause: clause.text, status: status,
          active: clause.active?, state: clause.ended, files: files.map(&:to_h) }
      end
    end

    # `standalone` holds the examples guarded with `guard: true`. `unusable`
    # counts the tags `check` rejects.
    Result = Data.define(:rows, :standalone, :scope, :capabilities, :unusable, :base) do
      def tagged = rows.sum(&:tagged)
      def unwritten = rows.sum(&:unwritten)

      def empty? = rows.empty? && standalone.empty?
    end

    def initialize(project, scope: nil, since: nil)
      @project = project
      @scope = scope
      @since = since
    end

    def call
      @project.ensure_guarded!
      rows = in_scope(@project.capabilities.flat_map { |capability| rows_of(capability) })
      standalone = @scope ? [] : suite.examples.select(&:standalone?)
      base, rows, standalone = since_base(rows, standalone) if @since

      Result.new(rows: rows, standalone: standalone, scope: @scope, capabilities: @project.capabilities.size,
                 unusable: unusable, base: base)
    end

    private

    def suite = @project.suite

    def rows_of(capability)
      capability.clauses.map do |clause|
        reference = Reference.new(capability: capability.name, clause_id: clause.id)
        Row.new(capability: capability.name, status: capability.status, clause: clause,
                files: files(clause, reference))
      end
    end

    # The files the clause declares, and any other file that carries its tag.
    def files(clause, reference)
      tagged = suite.proofs[reference].group_by(&:path)
      misplaced = misplaced_tags.fetch(reference, []).group_by(&:path)
      (clause.evaluations | tagged.keys | misplaced.keys).sort.map do |path|
        coverage(path, declared: clause.evaluations.include?(path), tagged: tagged.fetch(path, []),
                       misplaced: misplaced.fetch(path, []))
      end
    end

    def coverage(path, **)
      file = suite.file(path)
      examples = file ? file.examples : []
      Coverage.new(path: path, exists: !file.nil?, examples: examples.size,
                   untagged: examples.select { |example| example.references.empty? }, **)
    end

    def misplaced_tags = @misplaced_tags ||= suite.tags.select(&:misplaced?).group_by(&:reference)

    def in_scope(rows)
      return rows if @scope.nil?

      target = SCOPE.match(@scope)
      raise Error, "scope #{@scope.inspect} must be `<capability>` or `<capability>#I<n>`" if target.nil?

      found = rows.select do |row|
        row.capability == target[:capability] && [nil, row.clause.id].include?(target[:clause_id])
      end
      found.any? ? found : raise(Error, "nothing is named #{@scope} in #{@project.config.docs}/")
    end

    def since_base(rows, standalone)
      git = Git.new(@project.root)
      base = git.base(@since)
      changed = git.changed_files(base)
      [base, rows.select { |row| row.files.any? { |file| changed.include?(file.path) } },
       standalone.select { |example| changed.include?(example.path) }]
    end

    # One label for each tag: a tag that names nothing real counts as unresolved
    # even when it also sits on a group.
    def unusable
      resolved, unresolved = suite.tags.partition { |tag| @project.active?(tag.reference) }
      { unresolved: unresolved.size, misplaced: resolved.count(&:misplaced?),
        malformed: suite.findings.count { |finding| finding.code == "tag/malformed" } }
    end
  end
end

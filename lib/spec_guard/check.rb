# frozen_string_literal: true

module SpecGuard
  # Checks the written clauses against the tags in the suite: every active clause
  # on a built doc is proven, and every tag names a clause that exists. An example
  # guarded with `guard: true` names no clause, so only `diff` covers it.
  class Check
    PLANNED = /\A\d{4}-\d{2}-\d{2}\s+[—–-]+\s+planned\b/i

    Result = Data.define(:findings, :capabilities, :clauses, :standalone, :unwritten) do
      def errors = findings.select(&:error?)
      def ok? = errors.empty?
    end

    def initialize(project)
      @project = project
    end

    def call
      ensure_clauses!
      Result.new(findings: Finding.sort(findings), capabilities: capabilities.size,
                 clauses: capabilities.sum { |capability| capability.clauses.size },
                 standalone: suite.examples.count(&:standalone?),
                 unwritten: suite.examples.count { |example| example.unwritten? && !example.standalone? })
    end

    # What there is to report about one doc, which need not be saved yet.
    def doc(capability)
      tags = suite.tags.select { |tag| tag.reference.capability == capability.name }
      invalid = suite.findings.select { |finding| tags.any? { |tag| tag.path == finding.path } }
      invalid + doc_findings(capability) + tags.filter_map { |tag| tag_finding(tag, capability) }
    end

    private

    # A green run must mean that something was checked.
    def ensure_clauses!
      return if capabilities.any? || suite.tags.any? || suite.findings.any?

      raise Error, "no capability docs in #{@project.config.docs}/. `check` proves written clauses; for examples " \
                   "tagged `guard: true`, use `spec_guard diff`"
    end

    def capabilities = @project.capabilities

    def suite = @project.suite

    def findings
      suite.findings + nested_docs + capabilities.flat_map { |capability| doc_findings(capability) } +
        suite.tags.filter_map { |tag| tag_finding(tag, @project.capability(tag.reference.capability)) }
    end

    # A tag names a file with no folder in it, so a nested doc could never be
    # proven. Without this it would be ignored under a green run.
    def nested_docs
      docs = @project.config.docs
      (Dir.glob("**/*.md", base: @project.path(docs)) - Dir.glob("*.md", base: @project.path(docs))).map do |file|
        Finding.new(severity: :error, path: File.join(docs, file), code: "doc/nested",
                    message: "capability docs live directly in #{docs}/: use a name prefix in place of a folder " \
                             "(billing/plans.md becomes billing_plans.md)")
      end
    end

    def doc_findings(capability)
      capability.findings + plan_findings(capability) +
        capability.active_clauses.flat_map do |clause|
          (clause.evaluations.empty? ? unproven(capability, clause) : evaluations(capability, clause)) +
            (capability.built? ? idle(capability, clause) : [])
        end
    end

    # Plans are optional. `require_plan` turns on the checks for a team that
    # approves a written plan before it changes a capability.
    def plan_findings(capability)
      [plan_key(capability), (planned_entry(capability) if @project.config.require_plan)].compact
    end

    def plan_key(capability)
      plan = capability.plan
      if capability.amending?
        if plan.nil?
          return unless @project.config.require_plan

          report(:error, capability, "status/plan-unnamed", "an amending doc names its plan: add `plan: <path>`",
                 capability.line_of(/^status:/))
        elsif !File.file?(@project.path(plan))
          report(:warning, capability, "status/plan-missing", "plan #{plan} does not exist",
                 capability.line_of(/^plan:/))
        end
      elsif plan
        report(:error, capability, "status/plan-stale", "`plan:` belongs only on an amending doc",
               capability.line_of(/^plan:/))
      end
    end

    # An amending doc only warns: its status is set while the plan is still a
    # draft, before the entry can exist.
    def planned_entry(capability)
      planned = capability.history.grep(PLANNED)
      if capability.status == "planned" && planned.empty?
        report(:error, capability, "history/unplanned",
               "a planned doc has no `planned` history entry: add one with `spec_guard history`",
               capability.history_line)
      elsif capability.amending? && capability.plan && planned.none? { |entry| entry.include?(capability.plan) }
        report(:warning, capability, "history/unplanned", "no `planned` history entry names #{capability.plan} yet",
               capability.history_line)
      end
    end

    def unproven(capability, clause)
      if capability.built?
        [report(:error, capability, "clause/unproven",
                "#{clause.id} has no evaluation: tag the example that proves it, then run `spec_guard sync`",
                clause.line)]
      elsif capability.amending?
        [report(:warning, capability, "clause/in-flight", "#{clause.id} has no evaluation yet", clause.line)]
      else
        []
      end
    end

    def evaluations(capability, clause)
      # A withdrawn capability owes no proof, so its specs can go.
      return [] if capability.status == "deprecated"

      reference = capability.reference(clause)
      clause.evaluations.filter_map do |path|
        if !File.exist?(@project.path(path))
          report(:error, capability, "evaluation/missing-file", "#{clause.id} names #{path}, which does not exist",
                 clause.line)
        elsif !tagged_paths.fetch(reference, []).include?(path)
          report(:error, capability, "evaluation/untagged", "#{path} has no example tagged \"#{reference}\"",
                 clause.line)
        end
      end
    end

    # A built clause is not proven by an example that does nothing. One with no
    # assertion in its own file may have it in a helper elsewhere, so that warns.
    def idle(capability, clause)
      reference = capability.reference(clause)
      suite.proofs[reference].filter_map do |example|
        if example.unwritten? then proof(:error, example, "proof/unwritten", "has no body, so", reference)
        elsif example.skipped? then proof(:error, example, "proof/skipped", "is skipped, so", reference)
        elsif (group = suite.unused_group(example))
          proof(:error, example, "proof/unused", "is in the shared group “#{group}” that no spec names, so", reference)
        elsif example.assertions.zero?
          proof(:warning, example, "proof/no-assertion", "has no assertion in this file: confirm that", reference)
        end
      end
    end

    def proof(severity, example, code, state, reference)
      ending = severity == :error ? "it does not prove" : "it proves"
      Finding.new(severity: severity, path: example.path, line: example.line, code: code,
                  message: "“#{Wording.excerpt(example.title)}” #{state} #{ending} #{reference}")
    end

    def tagged_paths = @tagged_paths ||= suite.tags.group_by(&:reference).transform_values { |tags| tags.map(&:path) }

    def tag_finding(tag, capability)
      reference = tag.reference
      return unresolved(tag, "no capability doc is named #{reference.capability}.md") if capability.nil?

      clause = capability.clause(reference.clause_id)
      return unresolved(tag, "#{capability.name} defines no #{reference.clause_id}") if clause.nil?
      return unresolved(tag, "the clause is #{clause.ended}: retag or remove this example") unless clause.active?
      return if clause.evaluations.include?(tag.path)

      undeclared(tag, in_flight: capability.in_flight? && clause.evaluations.empty?)
    end

    def unresolved(tag, reason)
      Finding.new(severity: :error, path: tag.path, line: tag.line, column: tag.column, code: "tag/unresolved",
                  message: "tag \"#{tag.reference}\": #{reason}")
    end

    def undeclared(tag, in_flight:)
      Finding.new(severity: in_flight ? :warning : :error, path: tag.path, line: tag.line, column: tag.column,
                  code: in_flight ? "tag/in-flight" : "tag/undeclared",
                  message: "#{tag.reference} does not list this file in `evaluations:`: run `spec_guard sync`. If it " \
                           "is meant for another clause, first move it: " \
                           "`spec_guard tag … --replace '#{tag.reference}'`")
    end

    def report(severity, capability, code, message, line)
      Finding.new(severity: severity, path: capability.path, line: line, message: message, code: code)
    end
  end
end

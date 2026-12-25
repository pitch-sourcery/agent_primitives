# frozen_string_literal: true

module SpecGuard
  # Sets the status of a capability, and its plan. `built` also fills in the
  # `evaluations:` lists, and is refused while `check` would fail the doc.
  class StatusChange
    PLANNED = %w[planned amending].freeze

    def initialize(project, capability, status, plan: nil)
      @project = project
      @capability = capability
      @status = status
      @plan = plan
      @plan ||= capability&.plan if status == "amending"
      validate
    end

    # Makes the change, and returns the lines to print.
    def apply(document)
      changes = built? ? built_changes : {}
      changes.each { |clause, paths| document.set_clause(clause.id, "evaluations", paths) }
      document.set("plan", (@plan if @status == "amending"))
      document.set("status", @status)
      [*evaluations.describe(changes), *(warnings(document) if built?), "#{@capability.name} is #{@status}"]
    end

    # What the history says of it.
    def reason = [@status, @plan || @capability.plan].compact.join(": ")

    # Whether the history says it already.
    def recorded?
      @capability.status == @status && (@plan.nil? || @capability.history.any? { |entry| entry.include?(@plan) })
    end

    private

    def built? = @status == "built"

    def validate
      statuses = Capability::STATUSES
      raise Error, "status must be one of #{statuses.join(', ')}" unless statuses.include?(@status)
      raise Error, "--plan is only for planned and amending" if @plan && !PLANNED.include?(@status)
      raise Error, "plan #{@plan} does not exist" if @plan && !File.file?(@project.path(@plan))
      return unless @status == "amending" && @plan.nil? && @project.config.require_plan

      raise Error, "require_plan is on: name the plan with --plan"
    end

    def evaluations = @evaluations ||= Evaluations.new(@project.suite, @capability)

    def built_changes
      refuse(evaluations.owed)
      evaluations.changes
    end

    # Asks what `check` would say. Its warnings do not stand in the way.
    def warnings(document)
      result = Check.new(@project).doc(Capability.new(@capability.path, document.to_s))
      errors, warnings = result.partition(&:error?).map do |findings|
        findings.map { |finding| "#{finding.path}:#{finding.line}  #{finding.message}" }
      end
      refuse(errors)
      warnings
    end

    def refuse(reasons)
      raise Error, ["#{@capability.name} is not built yet:", *reasons].join("\n  ") if reasons.any?
    end
  end
end

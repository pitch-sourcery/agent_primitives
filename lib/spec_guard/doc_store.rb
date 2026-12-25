# frozen_string_literal: true

require_relative "capability_document"

module SpecGuard
  # Opens capability docs for an edit and saves them. An edit is made on the text,
  # so it is read back first: the result must be sound, and must say the same about
  # everything that was not to change.
  class DocStore
    def initialize(project)
      @project = project
    end

    def open(capability)
      fault = capability.findings.first
      raise Error, "#{capability.path}:#{fault.line} must be fixed first: #{fault.message}" if fault

      CapabilityDocument.new(capability.source)
    end

    def save(name, document)
      verify(name, document)
      @project.write(path(name), document.to_s)
    end

    def verify(name, document)
      result = Capability.new(path(name), document.to_s)
      fault = result.findings.first&.message || side_effect(@project.capability(name), result, document.touched)
      raise Error, "#{path(name)} was not changed, so make this edit by hand: #{fault}" if fault

      file = @project.path(path(name))
      return unless File.exist?(file)
      raise Error, "#{path(name)} is there already, and is not a capability doc" if @project.capability(name).nil?
      raise Error, "#{path(name)} is read-only" unless File.writable?(file)
    end

    private

    def path(name) = File.join(@project.config.docs, "#{name}.md")

    # What else the edit did, or nil. A new doc has nothing to lose.
    def side_effect(was, now, touched)
      return if was.nil?
      return "it would change another clause" if others(was, touched) != others(now, touched)
      return "it would change the status or the plan" if keys(was, touched) != keys(now, touched)

      "it would change the history" if now.history.first(was.history.size) != was.history
    end

    def others(capability, touched)
      capability.clauses.reject { |clause| touched.include?(clause.id) }.map { |clause| clause.with(line: nil) }
    end

    def keys(capability, touched)
      { "status" => capability.status, "plan" => capability.plan }.except(*touched)
    end
  end
end

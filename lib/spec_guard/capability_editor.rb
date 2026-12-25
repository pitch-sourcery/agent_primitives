# frozen_string_literal: true

require "date"
require "fileutils"
require_relative "capability_document"

module SpecGuard
  # The commands that write capability docs. Each one saves the doc only if the
  # result can still be read, and returns the lines to print.
  class CapabilityEditor
    NAME = /\A#{Reference::CAPABILITY}\z/

    def initialize(project, today: Date.today)
      @project = project
      @today = today
    end

    # Adds a clause, and the doc itself when this is its first.
    def add(name, text, status: nil, why: nil)
      raise Error, "#{name.inspect} is not a name: use letters, digits, - and _" unless NAME.match?(name)

      capability = @project.capability(name)
      raise Error, "#{name} exists: change its status with `spec_guard status`" if capability && status

      document = capability ? document(capability) : CapabilityDocument.build(name, status: first_status(status))
      id = next_id(capability)
      document.add_clause(id, sentence(text))
      document.add_history(entry("added: #{id}", why))
      save(name, document)
      ["#{name}##{id}  #{sentence(text)}", "Tag the example that proves it: #{@project.config.tag}: \"#{name}##{id}\""]
    end

    # Changes the words of a clause that nobody relies on yet.
    def reword(reference, text, why: nil)
      capability, clause = active(reference)
      unless capability.status == "shaping"
        raise Error, "#{capability.name} is #{capability.status}: use `spec_guard supersede`, which keeps the old " \
                     "promise on record"
      end

      edit(capability) do |document|
        document.set_clause(clause.id, "clause", sentence(text))
        document.add_history(entry("reworded: #{clause.id}", why))
      end
      ["#{reference}  #{sentence(text)}"]
    end

    # Replaces a clause with a new one, and keeps the old one on record.
    def supersede(reference, text, why: nil)
      capability, clause = active(reference)
      id = next_id(capability)
      edit(capability) do |document|
        document.add_clause(id, sentence(text))
        document.set_clause(clause.id, "evaluations", nil)
        document.set_clause(clause.id, "superseded_by", [id])
        document.set_clause(clause.id, "superseded_on", @today)
        document.add_history(entry("amended: #{clause.id} superseded by #{id}", why))
      end
      ["#{reference} is superseded by #{capability.name}##{id}", *retag(reference, "#{capability.name}##{id}")]
    end

    # Withdraws a clause, and keeps it on record.
    def retire(reference, why: nil)
      capability, clause = active(reference)
      edit(capability) do |document|
        document.set_clause(clause.id, "evaluations", nil)
        document.set_clause(clause.id, "retired_on", @today)
        document.add_history(entry("amended: #{clause.id} retired", why))
      end
      ["#{reference} is retired", *leftover(reference)]
    end

    # Sets the status. `plan` is the plan behind a planned or amending doc.
    def status(name, status, plan: nil, why: nil)
      capability = find(name)
      check_status(status, plan)
      changes = status == "built" ? proven_changes(capability) : {}
      edit(capability) do |document|
        changes.each { |clause, paths| document.set_clause(clause.id, "evaluations", paths) }
        document.set("plan", (plan if status == "amending"))
        document.set("status", status)
        reason = [status, plan || capability.plan].compact.join(": ")
        document.add_history(entry(reason, why)) unless [status, plan] == [capability.status, capability.plan]
      end
      [*describe(capability, changes), "#{name} is #{status}"]
    end

    # Adds an entry for what no other command records, such as a rejected option.
    def history(name, text)
      edit(find(name)) { |document| document.add_history(entry(text)) }
      ["Added to the history of #{name}"]
    end

    # Writes the `evaluations:` of every active clause from the tags. It never
    # removes the last proof of a clause: that is for `check` to report.
    def sync(name = nil)
      capabilities = name ? [find(name)] : @project.capabilities
      messages = capabilities.flat_map { |capability| sync_one(capability) }
      messages.empty? ? ["Every `evaluations:` list matches the tags"] : messages
    end

    private

    def sync_one(capability)
      lost, changes = changes(capability).partition { |_, paths| paths.empty? }.map(&:to_h)
      if changes.any?
        edit(capability) do |document|
          changes.each do |clause, paths|
            document.set_clause(clause.id, "evaluations", paths)
          end
        end
      end
      describe(capability, changes) +
        lost.keys.map { |clause| "#{capability.name}##{clause.id}: no example is tagged, so its list was left alone" }
    end

    # The clauses whose list differs from the tags, each with its new list.
    def changes(capability)
      capability.active_clauses.to_h { |clause| [clause, proving_files(capability, clause)] }
                .reject { |clause, paths| paths == clause.evaluations }
    end

    def describe(capability, changes)
      changes.map { |clause, paths| "#{capability.name}##{clause.id}: #{difference(clause.evaluations, paths)}" }
    end

    # The order already in the doc, then new files by name.
    def proving_files(capability, clause)
      reference = Reference.new(capability: capability.name, clause_id: clause.id)
      tagged = @project.suite.proofs[reference].map(&:path).uniq.sort
      (clause.evaluations & tagged) | tagged
    end

    def difference(old, new)
      changes = (new - old).map { |path| "+ #{path}" } + (old - new).map { |path| "- #{path}" }
      changes.empty? ? "removed repeated files" : changes.join(", ")
    end

    # A built doc owes a proof for every clause.
    def proven_changes(capability)
      unproven = capability.active_clauses.select { |clause| proving_files(capability, clause).empty? }
      return changes(capability) if unproven.empty?

      raise Error, "#{capability.name} is not built yet: no example is tagged for #{unproven.map(&:id).join(', ')}"
    end

    def check_status(status, plan)
      statuses = Capability::STATUSES
      raise Error, "status must be one of #{statuses.join(', ')}" unless statuses.include?(status)
      raise Error, "--plan is only for planned and amending" if plan && !%w[planned amending].include?(status)
      raise Error, "plan #{plan} does not exist" if plan && !File.file?(@project.path(plan))
      return unless status == "amending" && plan.nil? && @project.config.require_plan

      raise Error, "require_plan is on: name the plan with --plan"
    end

    def first_status(status)
      status ||= @project.config.require_plan ? "shaping" : Capability::DEFAULT_STATUS
      status.tap { check_status(status, nil) }
    end

    def find(name) = @project.capability(name) || raise(Error, "no capability doc is named #{name}.md")

    def active(reference)
      capability = find(reference.capability)
      clause = capability.clause(reference.clause_id)
      raise Error, "#{capability.name} defines no #{reference.clause_id}" if clause.nil?
      raise Error, "#{reference} is already #{clause.ended}" unless clause.active?

      [capability, clause]
    end

    # Ids are never reused, so a superseded or retired clause still counts.
    def next_id(capability)
      "I#{capability ? capability.clauses.map { |clause| clause.id.delete_prefix('I').to_i }.max.succ : 1}"
    end

    def sentence(text)
      Wording.one_line(text).tap { |line| raise Error, "the text is empty" if line.empty? }
    end

    def entry(text, why = nil)
      ["#{@today} — #{sentence(text).delete_suffix('.')}.", (sentence(why) if why)].compact.join(" ")
    end

    def retag(reference, replacement)
      proofs = @project.suite.proofs[reference]
      return [] if proofs.empty?

      ["Change each example that proved it, then tag it for the new clause:",
       *proofs.map { |example| "  spec_guard tag #{example.path}:#{example.line} '#{replacement}'" }]
    end

    def leftover(reference)
      proofs = @project.suite.proofs[reference]
      return [] if proofs.empty?

      ["Delete each example that proved it, or remove its tag:",
       *proofs.map { |example| "  #{example.path}:#{example.line}  #{example.title}" }]
    end

    def document(capability)
      fault = capability.findings.first
      raise Error, "#{capability.path}:#{fault.line} must be fixed first: #{fault.message}" if fault

      CapabilityDocument.new(capability.source)
    end

    def edit(capability, &) = save(capability.name, document(capability).tap(&))

    def save(name, document)
      path = File.join(@project.config.docs, "#{name}.md")
      fault = Capability.new(path, document.to_s).findings.first
      raise Error, "#{path} was not changed, because the result could not be read: #{fault.message}" if fault

      FileUtils.mkdir_p(File.dirname(@project.path(path)))
      File.write(@project.path(path), document.to_s)
    end
  end
end

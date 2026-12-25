# frozen_string_literal: true

require "date"
require_relative "doc_store"

module SpecGuard
  # The commands that write capability docs. Each one returns the lines to print.
  class CapabilityEditor
    NAME = /\A#{Reference::CAPABILITY}\z/
    DROPPED = /\bdropped: (#{Reference::CLAUSE_ID})\b/

    def initialize(project, today: Date.today)
      @project = project
      @today = today
      @store = DocStore.new(project)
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
      @store.save(name, document)
      ["#{name}##{id}  #{sentence(text)}", "Tag the example that proves it: #{@project.config.tag}: \"#{name}##{id}\""]
    end

    # Plans a case that will prove the clause: an example with no body, and its
    # file in the doc. Together they say what to build.
    def plan(reference, path, description)
      capability, clause = active(reference)
      if capability.built?
        raise Error, "#{capability.name} is built: run `spec_guard status #{capability.name} amending` first"
      end

      document = document(capability)
      document.set_clause(clause.id, "evaluations", clause.evaluations | [path])
      @store.verify(capability.name, document)
      ExamplePlanner.new(@project).plan(path, reference, sentence(description))
      @store.save(capability.name, document)
      ["#{reference} will be proven by #{path}: #{sentence(description)}"]
    end

    # Changes the words of a clause that nobody relies on yet.
    def reword(reference, text, why: nil)
      capability, clause = draft(reference, "supersede")
      edit(capability) do |document|
        document.set_clause(clause.id, "clause", sentence(text))
        document.add_history(entry("reworded: #{clause.id}", why))
      end
      ["#{reference}  #{sentence(text)}"]
    end

    # Takes out a clause that nobody relies on yet, such as when a plan is
    # dropped. A clause it was going to replace becomes active again.
    def remove(reference, why: nil)
      capability, clause = draft(reference, "retire")
      raise Error, "#{clause.id} is the only clause: delete #{capability.path} instead" if capability.clauses.one?

      restored = capability.clauses.select { |other| other.superseded_by == [clause.id] }
      edit(capability) do |document|
        document.remove_clause(clause.id)
        restore(document, capability, restored)
        document.add_history(entry("dropped: #{clause.id} “#{Wording.one_line(clause.text)}”", why))
      end
      ["#{reference} is removed", *restored.map { |other| "#{capability.name}##{other.id} is active again" },
       *leftover(reference)]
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
      plan ||= capability.plan if status == "amending"
      changes = status == "built" ? built_changes(capability) : {}
      document = document(capability)
      write_evaluations(document, changes)
      document.set("plan", (plan if status == "amending"))
      document.set("status", status)
      reason = [status, plan || capability.plan].compact.join(": ")
      document.add_history(entry(reason, why)) unless recorded?(capability, status, plan, why)
      warnings = status == "built" ? inspect_built(document, capability) : []
      @store.save(name, document)
      [*evaluations(capability).describe(changes), *warnings, "#{name} is #{status}"]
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
      fault = capability.findings.first
      return ["#{capability.path}:#{fault.line} was left alone: #{fault.message}"] if fault

      evaluations = evaluations(capability)
      lost, changes = evaluations.changes.partition { |_, paths| paths.empty? }.map(&:to_h)
      edit(capability) { |document| write_evaluations(document, changes) } if changes.any?
      evaluations.describe(changes) +
        lost.keys.map { |clause| "#{capability.name}##{clause.id}: no example is tagged, so its list was left alone" }
    end

    def evaluations(capability) = Evaluations.new(@project.suite, capability)

    def write_evaluations(document, changes)
      changes.each { |clause, paths| document.set_clause(clause.id, "evaluations", paths) }
    end

    # What `built` would write in the `evaluations:` lists.
    def built_changes(capability)
      evaluations(capability).tap { |evaluations| refuse_built(capability, evaluations.owed) }.changes
    end

    # Asks what `check` would say. Its warnings do not stand in the way.
    def inspect_built(document, capability)
      built = Capability.new(capability.path, document.to_s)
      errors, warnings = Check.new(@project).doc(built).partition(&:error?).map do |findings|
        findings.map { |finding| "#{finding.path}:#{finding.line}  #{finding.message}" }
      end
      refuse_built(capability, errors)
      warnings
    end

    def refuse_built(capability, reasons)
      raise Error, ["#{capability.name} is not built yet:", *reasons].join("\n  ") if reasons.any?
    end

    # Whether the history already says this, so that it is not said twice.
    def recorded?(capability, status, plan, why)
      details = [plan, (sentence(why) if why)].compact
      capability.status == status && details.all? { |text| capability.history.any? { |entry| entry.include?(text) } }
    end

    # Makes clauses active again, with the proofs that are still tagged for them.
    def restore(document, capability, clauses)
      clauses.each do |clause|
        document.set_clause(clause.id, "superseded_by", nil)
        document.set_clause(clause.id, "superseded_on", nil)
        files = evaluations(capability).files(clause)
        document.set_clause(clause.id, "evaluations", files) if files.any?
      end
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

    # An active clause that nobody can rely on yet: the main branch does not have
    # it, or has it in a doc that is still being shaped.
    def draft(reference, command)
      capability, clause = active(reference)
      return [capability, clause] if unmerged?(capability, clause)

      state = Git.new(@project.root).repository? ? "is already agreed" : "may be agreed, as there is no git repository"
      raise Error, "#{reference} #{state}: use `spec_guard #{command}`, which keeps the old promise on record"
    end

    def unmerged?(capability, clause)
      git = Git.new(@project.root)
      return capability.status == "shaping" unless git.repository?
      return true if (text = git.mainline_file(capability.path)).nil?

      merged = Capability.new(capability.path, text)
      merged.status == "shaping" || merged.clause(clause.id).nil?
    end

    # Ids are never reused, so a superseded or dropped clause still counts.
    def next_id(capability)
      return "I1" if capability.nil?

      ids = capability.clauses.map(&:id) + capability.history.flat_map { |entry| entry.scan(DROPPED) }.flatten
      "I#{ids.map { |id| id.delete_prefix('I').to_i }.max.succ}"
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

    def document(capability) = @store.open(capability)

    def edit(capability, &) = @store.save(capability.name, document(capability).tap(&))
  end
end

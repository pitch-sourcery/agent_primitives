# frozen_string_literal: true

require "date"
require "shellwords"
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

      document = capability ? document(capability) : new_document(name, status)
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
      ["#{reference} is removed", *after_removal(reference, restored.map { |other| capability.reference(other) })]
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
      ["#{reference} is superseded by #{capability.name}##{id}", *retag(proofs(reference), "#{capability.name}##{id}")]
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
      change = StatusChange.new(@project, capability, status, plan: plan)
      messages = nil
      edit(capability) do |document|
        messages = change.apply(document)
        text = entry(change.reason, why)
        document.add_history(text) unless why ? capability.history.include?(text) : change.recorded?
      end
      messages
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
      # A draft can lose a planned case. After that, a proof must not go unnoticed.
      lost, changes = evaluations.changes.partition { |_, paths| paths.empty? && !capability.draft? }.map(&:to_h)
      edit(capability) { |document| write_evaluations(document, changes) } if changes.any?
      evaluations.describe(changes) +
        lost.keys.map { |clause| "#{capability.reference(clause)}: no example is tagged, so its list was left alone" }
    rescue Error => e
      ["#{capability.path} was left alone: #{e.message}"]
    end

    def evaluations(capability) = Evaluations.new(@project.suite, capability)

    def write_evaluations(document, changes)
      changes.each { |clause, paths| document.set_clause(clause.id, "evaluations", paths.any? ? paths : nil) }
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

    def new_document(name, status)
      twin = @project.capabilities.find { |other| other.name.casecmp?(name) }
      raise Error, "#{name} differs from #{twin.name} only in case" if twin
      raise Error, "README.md describes the folder: use another name" if name.casecmp?("README")

      outer = @project.outer
      if outer
        raise Error, "this is inside the project at #{outer}: run it there. For a project of its own, make " \
                     "#{@project.config.specs}/ here first"
      end

      status ||= @project.config.require_plan ? "shaping" : Capability::DEFAULT_STATUS
      StatusChange.new(@project, nil, status)
      CapabilityDocument.build(name, status: status)
    end

    def find(name) = @project.capability(name) || raise(Error, "no capability doc is named #{name}.md")

    def active(reference)
      capability = find(reference.capability)
      clause = capability.clause(reference.clause_id)
      raise Error, "#{capability.name} defines no #{reference.clause_id}" if clause.nil?
      raise Error, "#{reference} is already #{clause.ended}" unless clause.active?

      [capability, clause]
    end

    # An active clause that nobody relies on yet.
    def draft(reference, command)
      capability, clause = active(reference)
      reason = Agreement.new(@project).reason(capability, clause)
      return [capability, clause] if reason.nil?

      raise Error, "#{reference} #{reason}: use `spec_guard #{command}`, which keeps the old promise on record"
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

    def after_removal(reference, names)
      active = names.map { |name| "#{name} is active again" }
      return active + leftover(reference) unless names.one?

      planned, written = proofs(reference).partition(&:unwritten?)
      active + retag(written, names.first) + list("Delete each case that was planned for it:", planned)
    end

    # Tagging comes first, because it does not move any lines.
    def retag(examples, replacement)
      commands = examples.flat_map do |example|
        ["  “#{Wording.excerpt(example.title)}”",
         "  spec_guard tag #{Shellwords.escape("#{example.path}:#{example.line}")} '#{replacement}'"]
      end
      return [] if commands.empty?

      ["Tag each example that proved it for #{replacement} before you add a line above it, then change it to " \
       "match and run `spec_guard sync`:", *commands]
    end

    def leftover(reference)
      list("Take the tag off each example that proved it, and delete the example if it proves nothing else:",
           proofs(reference))
    end

    def proofs(reference) = @project.suite.proofs[reference]

    def list(heading, examples)
      return [] if examples.empty?

      [heading, *examples.map { |example| "  #{example.path}:#{example.line}  #{example.title}" }]
    end

    def document(capability) = @store.open(capability)

    def edit(capability, &) = @store.save(capability.name, document(capability).tap(&))
  end
end

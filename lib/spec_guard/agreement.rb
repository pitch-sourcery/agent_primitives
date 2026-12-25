# frozen_string_literal: true

module SpecGuard
  # Tells whether people may already rely on a clause. Until then it can still be
  # reworded or removed; after that the old promise stays on record.
  class Agreement
    def initialize(project)
      @project = project
      @git = Git.new(project.root)
    end

    # Why people may rely on the clause, or nil. When in doubt, they may.
    def reason(capability, clause)
      return ("may be agreed, as there is no git repository" unless shaping?(capability)) unless @git.repository?
      return unless merged?(capability.name, clause)

      mainline ? "is already agreed" : "is committed, and no main branch was found to tell if it is merged"
    end

    private

    def mainline = @mainline ||= @git.mainline

    # Compared with where this work left the main branch. A doc that cannot be
    # read there may well hold the clause.
    def merged?(name, clause)
      doc = Baseline.new(@project, @git.base(mainline || "HEAD"), git: @git).capability(name)
      return false if doc.nil? || shaping?(doc)

      doc.findings.any? || !doc.clause(clause.id).nil?
    end

    # Nobody relies on a capability that is still being shaped.
    def shaping?(capability) = capability.status == "shaping"
  end
end

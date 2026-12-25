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
      name = capability.name
      if !@git.repository?
        "may be agreed, as there is no git repository" unless capability.shaping?
      elsif mainlines.any?
        "is already agreed" if mainlines.any? { |line| held?(line, name, clause) || landed?(line, name, clause) }
      elsif committed?(name, clause)
        "is committed, and no main branch was found to tell if it is merged (with a remote, " \
          "`git remote set-head origin --auto` finds it)"
      end
    end

    private

    def mainlines = @mainlines ||= @git.mainlines

    # A new repository has no commit yet.
    def committed?(name, clause) = @git.commit("HEAD") && held?("HEAD", name, clause)

    # Whether the clause was there when this work left the branch. A doc that cannot
    # be read there may well hold it.
    def held?(line, name, clause)
      doc = agreed_doc(@git.base(line), name)
      !doc.nil? && (doc.findings.any? || !doc.clause(clause.id).nil?)
    end

    # Whether the branch has the same clause now. After a squash merge, it is not
    # there where this work left the branch. Another clause can have the same id.
    def landed?(line, name, clause)
      text = agreed_doc(@git.commit(line), name)&.clause(clause.id)&.text
      !text.nil? && Wording.one_line(text) == Wording.one_line(clause.text)
    end

    # The doc at that commit, or nil. Nobody relies on one that is being shaped.
    def agreed_doc(commit, name)
      doc = Baseline.new(@project, commit, git: @git).capability(name)
      doc unless doc.nil? || doc.shaping?
    end
  end
end

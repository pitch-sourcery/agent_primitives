# frozen_string_literal: true

require_relative "diff/docs"
require_relative "diff/examples"

module SpecGuard
  # Compares the guarded specs, and the clauses they prove, with an earlier
  # revision. Reports what got smaller or different; growth is silent.
  #
  # Every finding is a notice, because each has an innocent cause as well as a
  # suspicious one. A person decides which it is.
  class Diff
    Result = Data.define(:findings, :base, :capabilities) do
      def clean? = findings.empty?
    end

    def initialize(project, base: "HEAD")
      @project = project
      @base = base
    end

    def call
      git = Git.new(@project.root)
      commit = git.base(@base)
      git.checkout(commit, [@project.config.docs, @project.config.specs]) do |directory|
        Result.new(findings: compare(@project.at(directory)), base: commit, capabilities: @project.capabilities.size)
      end
    end

    private

    def compare(before)
      @project.ensure_guarded! unless before.guarded?

      Finding.sort(Docs.new(before, @project).findings + Examples.new(before, @project).findings)
    end
  end
end

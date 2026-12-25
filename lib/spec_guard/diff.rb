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
    Result = Data.define(:findings, :base, :capabilities, :all) do
      def clean? = findings.empty?
    end

    # `all` covers the examples with no tag as well, but reports only the ones
    # that were removed, skipped or lost assertions.
    def initialize(project, base: "HEAD", all: project.config.all)
      @project = project
      @all = all
      @base = base
    end

    def call
      git = Git.new(@project.root)
      commit = git.base(@base)
      git.checkout(commit, [@project.config.docs, @project.config.specs]) do |directory|
        Result.new(findings: compare(@project.at(directory)), base: commit, all: @all,
                   capabilities: @project.capabilities.size)
      end
    end

    private

    def compare(before)
      ensure_examples!(before)
      examples = Examples.new(before, @project)
      Finding.sort(Docs.new(before, @project).findings + examples.findings + (@all ? examples.unguarded : []))
    end

    # A quiet run must mean that something was compared.
    def ensure_examples!(before)
      return if [before, @project].any? { |project| project.guarded? || (@all && project.suite.unguarded.any?) }
      raise Error, "no examples in #{@project.config.specs}/" if @all

      @project.ensure_guarded!
    end
  end
end

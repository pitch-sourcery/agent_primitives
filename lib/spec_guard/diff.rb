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
    def initialize(project, base: "HEAD", all: nil)
      @project = project
      @all = all
      @base = base
    end

    def call
      git = Git.new(@project.root)
      baseline = Baseline.new(@project, git.base(@base), git: git)
      # Turning the setting off must not hide what it covered.
      @all = @project.config.all || baseline.config.all if @all.nil?
      findings = baseline.open { |before| compare(before) }
      Result.new(findings: findings, base: baseline.commit, all: @all, capabilities: @project.capabilities.size)
    end

    private

    def compare(before)
      ensure_examples!(before)
      Finding.sort(Docs.new(before, @project).findings + Examples.new(before, @project).findings(all: @all))
    end

    # A quiet run must mean that something was compared.
    def ensure_examples!(before)
      return if [before, @project].any? { |project| project.guarded? || (@all && project.suite.unguarded.any?) }
      raise Error, "no examples in #{@project.config.specs}/" if @all

      @project.ensure_guarded!
    end
  end
end

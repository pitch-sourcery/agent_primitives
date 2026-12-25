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
      config = config_at(git, commit)
      git.checkout(commit, [config.docs, config.specs]) do |directory|
        Result.new(findings: compare(Project.new(directory, config: config)), base: commit, all: @all,
                   capabilities: @project.capabilities.size)
      end
    end

    private

    # The folders that held the specs and docs then, so that settings cannot move
    # them out of sight. A folder that did not exist then is looked for where it
    # is now.
    def config_at(git, commit)
      settings = settings_at(git, commit)
      folders = %i[docs specs].to_h do |key|
        folder = settings.public_send(key)
        [key, git.folder?(commit, folder) ? folder : @project.config.public_send(key)]
      end
      @project.config.with(**folders)
    end

    def settings_at(git, commit)
      Config.parse(git.file(commit, Config::FILE) || "")
    rescue Error
      Config.new
    end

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

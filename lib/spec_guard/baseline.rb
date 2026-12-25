# frozen_string_literal: true

require_relative "git"

module SpecGuard
  # The project as it stood at an earlier commit.
  class Baseline
    attr_reader :commit

    def initialize(project, commit, git: Git.new(project.root))
      @project = project
      @commit = commit
      @git = git
    end

    # Yields the project, checked out in a temporary directory.
    def open
      @git.checkout(commit, [config.docs, config.specs]) { |root| yield Project.new(root, config: config) }
    end

    # One capability doc, or nil when there was none.
    def capability(name)
      path = File.join(config.docs, "#{name}.md")
      source = @git.file(commit, path)
      source && Capability.new(path, source)
    end

    # The settings of today, with the folders and the `all` of then, so that new
    # settings cannot put anything out of sight. A folder that did not exist then
    # is looked for where it is now.
    def config
      @config ||= begin
        folders = %i[docs specs].to_h { |key| [key, settings.public_send(key)] }
                                .select { |_, folder| @git.folder?(commit, folder) }
        @project.config.with(**folders, all: settings.all)
      end
    end

    private

    def settings
      @settings ||= Config.parse(@git.file(commit, Config::FILE) || "")
    rescue Error
      @settings = Config.new
    end
  end
end

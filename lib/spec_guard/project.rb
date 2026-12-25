# frozen_string_literal: true

require "fileutils"
require "pathname"

module SpecGuard
  # An app's capability docs and spec suite, read from one directory.
  class Project
    attr_reader :root, :config

    def initialize(root, config: Config.load(root))
      @root = root
      @config = config
      [config.docs, config.specs].each { |folder| ensure_real!(folder) }
    end

    def path(relative) = File.join(root, relative)

    # The project around this folder, when this one shows no sign of being one.
    def outer
      signs = [Config::FILE, config.specs]
      home = Pathname.new(root).ascend.find { |folder| signs.any? { |sign| folder.join(sign).exist? } }
      home unless home&.to_s == root
    end

    # Writes a file whole or not at all, so that an interrupted command, or one
    # that reads at the same time, never sees half of it.
    def write(relative, text)
      file = path(relative)
      FileUtils.mkdir_p(File.dirname(file))
      existing = File.exist?(file)
      raise Error, "#{relative} is read-only" if existing && !File.writable?(file)

      file = File.realpath(file) if existing
      draft = "#{file}.#{Process.pid}.tmp"
      File.binwrite(draft, text)
      File.chmod(File.stat(file).mode, draft) if existing
      File.rename(draft, file)
    ensure
      FileUtils.rm_f(draft) if draft
    end

    # Makes commands that write wait for each other. Without this, two at once can
    # give the same id to two clauses, or lose each other's edit.
    def lock
      return yield if Gem.win_platform? # which cannot open a folder

      File.open(root) do |folder|
        folder.flock(File::LOCK_EX)
        yield
      end
    end

    def suite = @suite ||= Suite.new(root, config.specs)

    def capabilities
      @capabilities ||= doc_paths.map do |relative|
        Capability.new(relative, File.read(path(relative), encoding: "UTF-8"))
      end
    end

    def capability(name) = capabilities.find { |capability| capability.name == name }

    def clause(reference) = capability(reference.capability)&.clause(reference.clause_id)

    def active?(reference) = clause(reference)&.active? || false

    # A README describes the folder, so it is not a capability.
    def doc_paths
      Dir.glob("*.md", base: path(config.docs)).reject { |file| file.casecmp?("README.md") }
         .map { |file| File.join(config.docs, file) }.select { |relative| File.file?(path(relative)) }
    end

    def guarded? = Dir.exist?(path(config.docs)) || suite.examples.any? || suite.findings.any?

    def ensure_guarded!
      return if guarded?

      raise Error, "nothing is guarded: add `guard: true` to an example in #{config.specs}/, " \
                   "or cover the whole suite with `spec_guard diff --all`"
    end

    private

    # Git records a link and not what is behind it, so `diff` could not see it.
    def ensure_real!(folder)
      return unless Dir.exist?(path(folder))
      return if File.realpath(path(folder)) == File.join(File.realpath(root), folder)

      raise Error, "#{folder} is behind a symbolic link: name the real folder in #{Config::FILE}"
    end
  end
end

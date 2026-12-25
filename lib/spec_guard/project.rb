# frozen_string_literal: true

module SpecGuard
  # An app's capability docs and spec suite, read from one directory.
  class Project
    attr_reader :root, :config

    def initialize(root, config: Config.load(root))
      @root = root
      @config = config
    end

    # The same project as it stood in another directory, such as a past revision.
    def at(directory) = self.class.new(directory, config: config)

    def path(relative) = File.join(root, relative)

    def suite = @suite ||= Suite.new(root, config.specs)

    def capabilities
      @capabilities ||= Dir.glob("*.md", base: path(config.docs)).map do |file|
        relative = File.join(config.docs, file)
        Capability.new(relative, File.read(path(relative), encoding: "UTF-8"))
      end
    end

    def capability(name) = capabilities.find { |capability| capability.name == name }

    def clause(reference) = capability(reference.capability)&.clause(reference.clause_id)

    def active?(reference) = clause(reference)&.active? || false

    def guarded? = Dir.exist?(path(config.docs)) || suite.examples.any? || suite.findings.any?

    def ensure_guarded!
      return if guarded?

      raise Error, "nothing is guarded: add `guard: true` to an example in #{config.specs}/, " \
                   "or cover the whole suite with `spec_guard diff --all`"
    end
  end
end

# frozen_string_literal: true

require "yaml"

module SpecGuard
  # Settings from `.spec_guard.yml` in the project root. Every key is optional.
  Config = Data.define(:docs, :specs, :tag, :require_plan)

  class Config # :nodoc:
    FILE = ".spec_guard.yml"
    DEFAULTS = { docs: "docs/capabilities", specs: "spec", tag: "guard", require_plan: false }.freeze
    TAGS = %w[guard intent].freeze

    def self.load(root)
      path = File.join(root, FILE)
      return new unless File.exist?(path)

      settings = YAML.safe_load_file(path, symbolize_names: true) || {}
      raise Error, "#{FILE} must be a mapping" unless settings.is_a?(Hash)

      unknown = settings.keys - DEFAULTS.keys
      raise Error, "#{FILE} has unknown settings: #{unknown.join(', ')}" if unknown.any?

      new(**settings)
    rescue Psych::Exception => e
      raise Error, "#{FILE} is not valid YAML (#{e.message})"
    end

    def initialize(**settings)
      settings = DEFAULTS.merge(settings)
      raise Error, "#{FILE}: tag must be guard or intent" unless TAGS.include?(settings[:tag])
      raise Error, "#{FILE}: require_plan must be true or false" unless [true, false].include?(settings[:require_plan])

      super(**settings, docs: folder(settings[:docs]), specs: folder(settings[:specs]))
    end

    private

    def folder(path) = path.to_s.delete_suffix("/")
  end
end

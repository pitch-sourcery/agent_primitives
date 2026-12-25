# frozen_string_literal: true

require "pathname"
require "yaml"

module SpecGuard
  # Settings from `.spec_guard.yml` in the project root. Every key is optional.
  Config = Data.define(:docs, :specs, :tag, :require_plan, :all)

  class Config # :nodoc:
    FILE = ".spec_guard.yml"
    DEFAULTS = { docs: "docs/capabilities", specs: "spec", tag: "guard", require_plan: false, all: false }.freeze
    TAGS = %w[guard intent].freeze

    def self.load(root)
      path = File.join(root, FILE)
      File.exist?(path) ? parse(File.read(path, encoding: "UTF-8")) : new
    end

    def self.parse(text)
      settings = YAML.safe_load(text, symbolize_names: true) || {}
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

      unclear = settings.slice(:require_plan, :all).find { |_, value| value != true && value != false }
      raise Error, "#{FILE}: #{unclear.first} must be true or false" if unclear

      super(**settings, docs: folder(settings[:docs]), specs: folder(settings[:specs]))
    end

    private

    def folder(path)
      if path.is_a?(String) && !path.empty?
        clean = Pathname.new(path).cleanpath
        return clean.to_s unless clean.absolute? || [".", ".."].include?(clean.each_filename.first)
      end

      raise Error, "#{FILE}: #{path.inspect} is not a folder inside the project"
    end
  end
end

# frozen_string_literal: true

module SpecGuard
  # Writes a case that is still to be built, as an example with no body. RSpec
  # reports it as pending until someone writes it.
  class ExamplePlanner
    HELPERS = %w[rails_helper spec_helper].freeze

    def initialize(project)
      @project = project
    end

    def plan(path, reference, description)
      ensure_spec_path!(path)
      example = "it #{quote(description)}, #{@project.config.tag}: \"#{reference}\""
      file = @project.suite.file(path)
      save(path, file ? insert(file, example, description) : build(path, example), reference)
    end

    private

    def ensure_spec_path!(path)
      return if path.start_with?("#{@project.config.specs}/") && path.end_with?("_spec.rb")

      raise Error, "#{path} is not a spec file: name one in #{@project.config.specs}/ that ends in _spec.rb"
    end

    def build(path, example)
      helper = HELPERS.find { |name| File.file?(@project.path(File.join(@project.config.specs, "#{name}.rb"))) }
      title = File.basename(path, "_spec.rb").tr("_", " ").capitalize
      ["# frozen_string_literal: true", "", *(["require \"#{helper}\"", ""] if helper),
       "RSpec.describe #{quote(title)} do", "  #{example}", "end", ""].join("\n")
    end

    # The example goes last in the file's first group.
    def insert(file, example, description)
      twin = file.examples.find { |other| other.name == description }
      raise Error, "#{file.path}:#{twin.line} already has that name: use `spec_guard tag`" if twin

      group = file.calls.find(&:group?)
      raise Error, "#{file.path} has no `describe` block that ends on its own line: add it by hand" if group.nil?

      lines = File.readlines(@project.path(file.path), encoding: "UTF-8")
      place(lines, group, example) || raise(Error, "#{file.path} was not changed: add the example by hand")
    end

    def place(lines, group, example)
      closing = group.block.closing_loc.start_line - 1
      return unless lines[closing].strip == "end"

      margin = "#{lines[closing][/\A\s*/]}  "
      before = lines[closing - 1]
      spaced = before.strip.empty? || closing == group.line || before.match?(/\A#{margin}it ["']/)
      lines.insert(closing, *("\n" unless spaced), "#{margin}#{example}\n").join
    end

    def quote(text) = "\"#{text.gsub(/["\\]|#(?=[{$@])/) { |character| "\\#{character}" }}\""

    def save(path, source, reference)
      result = SpecFile.new(path, source)
      unless result.valid? && result.examples.any? { |example| example.references.include?(reference) }
        raise Error, "#{path} was not changed: add the example by hand"
      end

      FileUtils.mkdir_p(File.dirname(@project.path(path)))
      File.write(@project.path(path), source)
    end
  end
end

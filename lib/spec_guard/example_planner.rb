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
      save(path, file ? insert(file, example, description) : build(path, example), reference, description)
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

    # The example goes last in the file's first group that runs where it stands.
    def insert(file, example, description)
      twin = file.examples.find { |other| other.name == description }
      raise Error, "#{file.path}:#{twin.line} already has that name: use `spec_guard tag`" if twin

      group = first_group(file)
      raise Error, "#{file.path} has no `describe` to use: add the example by hand" if group.nil?

      # As bytes, because the file can be in any encoding.
      source = place(File.binread(@project.path(file.path)).lines, group, example.b)
      raise Error, "#{file.path} was not changed: add the example by hand" if source.nil?

      source.force_encoding(Encoding::UTF_8)
    end

    # Not a shared group or one that is skipped, nor a group inside one of those.
    def first_group(file)
      groups = file.calls.select(&:group?)
      apart = groups.select { |group| group.shared? || group.skipped? }.map { |group| group.node.location }
      groups.find do |group|
        start = group.node.location.start_offset
        apart.none? { |other| start.between?(other.start_offset, other.end_offset) }
      end
    end

    def place(lines, group, example)
      closing = group.block.closing_loc.start_line - 1
      return unless lines[closing].strip == "end"

      margin = "#{lines[closing][/\A\s*/]}  "
      before = lines[closing - 1]
      spaced = before.strip.empty? || closing == group.line || before.match?(/\A#{margin}it ["']/)
      newline = lines[closing].end_with?("\r\n") ? "\r\n" : "\n"
      lines.insert(closing, *(newline unless spaced), "#{margin}#{example}#{newline}").join
    end

    def quote(text) = "\"#{text.gsub(/["\\]|#(?=[{$@])/) { |character| "\\#{character}" }}\""

    # Read back, in case the file is in an encoding that cannot hold the name.
    def planned?(example, reference, description)
      example.references.include?(reference) && example.name == description
    end

    def save(path, source, reference, description)
      result = SpecFile.new(path, source)
      unless result.valid? && result.examples.any? { |other| planned?(other, reference, description) }
        raise Error, "#{path} was not changed: add the example by hand"
      end

      FileUtils.mkdir_p(File.dirname(@project.path(path)))
      File.write(@project.path(path), source)
    end
  end
end

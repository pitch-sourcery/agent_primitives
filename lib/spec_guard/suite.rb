# frozen_string_literal: true

require_relative "spec_file"

module SpecGuard
  # The spec files of a project.
  class Suite
    TAGGED = /\b(?:guard|intent)\b/

    def initialize(root, directory)
      @root = root
      @directory = directory
      @files = {}
    end

    # The guarded examples.
    def examples = @examples ||= tagged_files.flat_map(&:examples).select(&:guarded?)

    # The rest, except for those marked `guard: false`.
    def unguarded
      @unguarded ||= paths.flat_map { |path| file(path).examples }.reject { |item| item.guarded? || item.exempt? }
    end

    # The tags that name a clause.
    def tags = @tags ||= tagged_files.flat_map(&:tags)

    def findings = tagged_files.flat_map(&:findings)

    # The examples proving each clause, keyed by its reference.
    def proofs
      @proofs ||= examples.each_with_object(Hash.new { |_, _| [] }) do |example, proofs|
        example.references.each { |reference| proofs[reference] += [example] }
      end
    end

    # Whether a file is part of both suites and reads the same.
    def same?(other, path)
      include?(path) && file(path).content == other.file(path)&.content
    end

    def include?(path) = (@known ||= paths.to_set).include?(path)

    # The name of a shared group around the example that nothing in the specs
    # folder mentions again, so that the example never runs. nil when there is none.
    def unused_group(example) = example.shared_groups.find { |name| mentions(name) < 2 }

    # nil when the file does not exist.
    def file(relative)
      @files.fetch(relative) do
        path = File.join(@root, relative)
        @files[relative] = File.file?(path) ? SpecFile.new(relative, File.read(path, encoding: "UTF-8")) : nil
      end
    end

    private

    # How often a name is written in the specs folder, as a string or a symbol.
    def mentions(name)
      word = /(?<!\w)#{Regexp.escape(name)}(?!\w)/
      ruby.sum { |text| text.scan(word).size }
    end

    # Every Ruby file in the folder, because support files include groups as well.
    def ruby
      @ruby ||= Dir.glob("**/*.rb", base: File.join(@root, @directory))
                   .map { |file| File.join(@root, @directory, file) }.select { |file| File.file?(file) }
                   .map { |file| File.read(file, encoding: "UTF-8").scrub }
    end

    # Most spec files carry no tag, so only the ones that mention one are parsed.
    def tagged_files
      @tagged_files ||= paths.filter_map do |path|
        file(path) if TAGGED.match?(File.read(File.join(@root, path), encoding: "UTF-8").scrub)
      end
    end

    def paths
      @paths ||= Dir.glob("**/*_spec.rb", base: File.join(@root, @directory))
                    .map { |name| File.join(@directory, name) }
                    .select { |path| File.file?(File.join(@root, path)) }
    end
  end
end

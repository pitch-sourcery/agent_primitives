# frozen_string_literal: true

require_relative "spec_file"

module SpecGuard
  # The spec files of a project.
  class Suite
    INCLUSION = Regexp.union(Inclusion::ALL)
    TAGGED = /\b(?:guard|intent)\b/

    def initialize(root, directory)
      @root = root
      @directory = directory
      @files = {}
      @included = Hash.new { |included, name| included[name] = included?(name) }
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
    # folder includes, so that the example never runs. nil when there is none.
    def unused_group(example) = example.shared_groups.find { |name| !@included[name] }

    # nil when the file does not exist.
    def file(relative)
      @files.fetch(relative) do
        @files[relative] = (SpecFile.new(relative, read(relative)) if File.file?(File.join(@root, relative)))
      end
    end

    private

    # Support files include groups as well. Only the files that could name the
    # group are parsed.
    def included?(name)
      ruby.any? { |path, text| (INCLUSION.match?(text) || text.include?(name)) && file(path).includes?(name) }
    end

    # Every Ruby file in the folder, with its text.
    def ruby = @ruby ||= list("**/*.rb").to_h { |path| [path, read(path).scrub] }

    # Most spec files carry no tag, so only the ones that mention one are parsed.
    def tagged_files
      @tagged_files ||= paths.select { |path| TAGGED.match?(read(path).scrub) }.map { |path| file(path) }
    end

    def paths = @paths ||= list("**/*_spec.rb")

    def list(pattern)
      Dir.glob(pattern, base: File.join(@root, @directory)).map { |name| File.join(@directory, name) }
         .select { |path| File.file?(File.join(@root, path)) }
    end

    def read(path) = File.read(File.join(@root, path), encoding: "UTF-8")
  end
end

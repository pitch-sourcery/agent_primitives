# frozen_string_literal: true

require_relative "spec_file"

module SpecGuard
  # Every spec file in a project that carries a tag.
  class Suite
    TAGGED = /\b(?:guard|intent)\b/

    def initialize(root, directory)
      @root = root
      @directory = directory
      @files = {}
    end

    # The guarded examples.
    def examples = @examples ||= tagged_files.flat_map(&:examples).select(&:guarded?)

    # The tags that name a clause.
    def tags = @tags ||= tagged_files.flat_map(&:tags)

    def findings = tagged_files.flat_map(&:findings)

    # The examples proving each clause, keyed by its reference.
    def proofs
      @proofs ||= examples.each_with_object(Hash.new { |_, _| [] }) do |example, proofs|
        example.references.each { |reference| proofs[reference] += [example] }
      end
    end

    # nil when the file does not exist.
    def file(relative)
      @files.fetch(relative) do
        path = File.join(@root, relative)
        @files[relative] = File.file?(path) ? SpecFile.new(relative, File.read(path, encoding: "UTF-8")) : nil
      end
    end

    private

    # Most spec files carry no tag, so only the ones that mention one are parsed.
    def tagged_files
      @tagged_files ||= Dir.glob("**/*_spec.rb", base: File.join(@root, @directory)).filter_map do |name|
        relative = File.join(@directory, name)
        file(relative) if TAGGED.match?(File.read(File.join(@root, relative), encoding: "UTF-8").scrub)
      end
    end
  end
end

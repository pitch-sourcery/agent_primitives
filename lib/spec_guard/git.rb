# frozen_string_literal: true

require "fileutils"
require "open3"
require "stringio"
require "tmpdir"

module SpecGuard
  # The git commands the reports need, run without a shell.
  class Git
    def initialize(root)
      @root = root
    end

    # Where to look for the branch that work is merged into. HEAD comes last, so
    # that without one only uncommitted work counts as new.
    MAINLINES = %w[origin/HEAD origin/main origin/master main master HEAD].freeze

    # The file as it stood where this work left the main branch, or nil.
    def mainline_file(path)
      ref = MAINLINES.find { |name| run("rev-parse", "--verify", "--quiet", "#{name}^{commit}") }
      ref && file(base(ref), path)
    end

    # A file as it stood at `commit`, or nil.
    def file(commit, path) = run("show", "#{commit}:./#{path}")

    def repository? = !run("rev-parse", "--git-dir").nil?

    # Where this work started: the merge base of `ref` and HEAD. A commit
    # someone else has since pushed to `ref` is not part of this change.
    def base(ref)
      raise Error, "not a git repository: #{@root}" unless repository?

      commit = run("rev-parse", "--verify", "--quiet", "--end-of-options", "#{ref}^{commit}")
      raise Error, "cannot resolve #{ref.inspect} to a commit" unless commit

      sha = commit.lines.last.strip
      (run("merge-base", sha, "HEAD") || sha).strip
    end

    def folder?(commit, path) = !run!("ls-tree", commit, "--", path).empty?

    # Yields a temporary directory holding `paths` as they stood at `commit`. A
    # path that did not exist then is left out. Reads the objects themselves:
    # `git archive` would leave out what `.gitattributes` marks `export-ignore`.
    def checkout(commit, paths)
      Dir.mktmpdir("spec-guard") do |directory|
        listing = run!("ls-tree", "-r", "-z", commit, "--", *paths).split("\0")
        blobs = listing.filter_map { |entry| entry.match(/\A(?<mode>1[02]0)\d+ blob (?<id>\h+)\t(?<path>.+)\z/m) }
        ensure_folders!(blobs, paths)
        write(blobs, directory) if blobs.any?
        yield directory
      end
    end

    # Files that differ from `commit`, new and uncommitted ones included.
    # `--relative` because the project can be a subdirectory of the repository.
    def changed_files(commit)
      run!("diff", "--name-only", "--relative", "-z", commit).split("\0") |
        run!("ls-files", "--others", "--exclude-standard", "-z").split("\0")
    end

    private

    # Output, or nil when git fails.
    def run(*)
      output, _error, status = Open3.capture3("git", "-C", @root, *)
      output.force_encoding(Encoding::UTF_8) if status.success?
    end

    def run!(command, *) = run(command, *) || raise(Error, "git #{command} failed in #{@root}")

    # What a link points to is not in the listing, and would look deleted.
    def ensure_folders!(blobs, paths)
      link = blobs.find { |blob| blob[:mode] == "120" && paths.include?(blob[:path]) }
      return if link.nil?

      raise Error, "#{link[:path]} is a symbolic link: name the real folder in #{Config::FILE}"
    end

    def write(blobs, directory)
      output, status = Open3.capture2("git", "-C", @root, "cat-file", "--batch",
                                      stdin_data: blobs.map { |blob| "#{blob[:id]}\n" }.join, binmode: true)
      raise Error, "git cat-file failed in #{@root}" unless status.success?

      stream = StringIO.new(output)
      blobs.each do |blob|
        body = stream.read(stream.gets.split.last.to_i)
        stream.read(1)
        path = File.join(directory, blob[:path])
        FileUtils.mkdir_p(File.dirname(path))
        blob[:mode] == "120" ? File.symlink(body, path) : File.binwrite(path, body)
      end
    end
  end
end

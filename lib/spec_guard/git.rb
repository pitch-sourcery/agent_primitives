# frozen_string_literal: true

require "fileutils"
require "open3"
require "pathname"
require "stringio"
require "tmpdir"

module SpecGuard
  # The git commands the reports need, run without a shell.
  class Git
    # Where to look for the branches that work is merged into.
    MAINLINES = %w[upstream/HEAD upstream/main upstream/master origin/HEAD origin/main origin/master
                   main master].freeze

    # Git sets the first four for a hook. They would win over the folder given with
    # `-C`. The last one keeps its messages in English.
    ENVIRONMENT = { "GIT_DIR" => nil, "GIT_WORK_TREE" => nil, "GIT_INDEX_FILE" => nil, "GIT_PREFIX" => nil,
                    "LC_ALL" => "C" }.freeze

    def initialize(root)
      @root = root
    end

    # Every main branch there is, because one of them can be out of date. The one
    # that is checked out holds this work, so it counts only when no remote has one.
    # A branch with no commit in common, such as an old `master`, is another history.
    def mainlines
      found = MAINLINES.select { |name| commit(name) }
      found -= [run("symbolic-ref", "--quiet", "--short", "HEAD")&.strip] if found.any? { |name| name.include?("/") }
      related = found.select { |name| common(commit(name)) }
      related.empty? ? found : related
    end

    # The id of the commit that a name stands for, or nil. Older versions of git
    # print the `--end-of-options` as well.
    def commit(ref)
      output = run("rev-parse", "--verify", "--quiet", "--end-of-options", "#{ref}^{commit}")
      output && output.lines.last.strip
    end

    # A file as it stood at `commit`, or nil.
    def file(commit, path) = run("show", "#{commit}:./#{path}")

    def repository?
      _output, error, status = Open3.capture3(ENVIRONMENT, "git", "-C", @root, "rev-parse", "--git-dir")
      return true if status.success?
      return false if error.include?("not a git repository")

      raise Error, "git cannot read #{@root}: #{error.strip.delete_prefix('fatal: ')}"
    end

    # Where this work started: the merge base of `ref` and HEAD. A commit
    # someone else has since pushed to `ref` is not part of this change.
    def base(ref)
      raise Error, "not a git repository: #{@root}" unless repository?

      commit = commit(ref)
      raise Error, "cannot resolve #{ref.inspect} to a commit" unless commit

      common(commit) ||
        raise(Error, "this work and #{ref.inspect} have no commit in common: fetch the full history " \
                     "(`fetch-depth: 0` in GitHub Actions)")
    end

    # The last commit that both this work and another commit hold, or nil.
    def common(commit) = run("merge-base", commit, "HEAD")&.strip

    def folder?(commit, path) = !run!("ls-tree", commit, "--", path).empty?

    # Yields a temporary directory holding `paths` as they stood at `commit`. A
    # path that did not exist then is left out. Reads the objects themselves:
    # `git archive` would leave out what `.gitattributes` marks `export-ignore`.
    def checkout(commit, paths)
      Dir.mktmpdir("spec-guard") do |directory|
        listing = run!("ls-tree", "-r", "-z", commit, "--", *paths).split("\0")
        blobs = listing.filter_map { |entry| entry.match(/\A(?<mode>1[02]0)\d+ blob (?<id>\h+)\t(?<path>.+)\z/m) }
        write(commit, blobs, directory) if blobs.any?
        refuse_submodules(listing, paths)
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
      output, _error, status = Open3.capture3(ENVIRONMENT, "git", "-C", @root, *)
      output.force_encoding(Encoding::UTF_8) if status.success?
    end

    def run!(command, *) = run(command, *) || raise(Error, "git #{command} failed in #{@root}")

    # The files of a submodule are in another repository.
    def refuse_submodules(listing, paths)
      folder = listing.grep(/\A160000 /).map { |entry| entry.split("\t", 2).last }
                      .find { |module_path| paths.any? { |path| "#{path}/".start_with?("#{module_path}/") } }
      raise Error, "#{folder} is a git submodule: run spec_guard inside it" if folder
    end

    def write(commit, blobs, directory)
      output, status = Open3.capture2(ENVIRONMENT, "git", "-C", @root, "cat-file", "--batch",
                                      stdin_data: blobs.map { |blob| "#{blob[:id]}\n" }.join, binmode: true)
      raise Error, "git cat-file failed in #{@root}" unless status.success?

      stream = StringIO.new(output)
      blobs.each do |blob|
        body = stream.read(stream.gets.split.last.to_i)
        stream.read(1)
        path = File.join(directory, blob[:path])
        FileUtils.mkdir_p(File.dirname(path))
        body = linked(commit, blob[:path], body) if blob[:mode] == "120"
        File.binwrite(path, body) if body
      end
    end

    # What a linked file held at `commit`, or nil when it was not in the project.
    def linked(commit, path, target)
      file(commit, Pathname.new(path).dirname.join(target.force_encoding(Encoding::UTF_8)).cleanpath)
    end
  end
end

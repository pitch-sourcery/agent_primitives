# frozen_string_literal: true

require "open3"
require "tmpdir"

module SpecGuard
  # The git commands the reports need, run without a shell.
  class Git
    def initialize(root)
      @root = root
    end

    # Where this work started: the merge base of `ref` and HEAD. A commit
    # someone else has since pushed to `ref` is not part of this change.
    def base(ref)
      raise Error, "not a git repository: #{@root}" unless run("rev-parse", "--git-dir")

      commit = run("rev-parse", "--verify", "--quiet", "--end-of-options", "#{ref}^{commit}")
      raise Error, "cannot resolve #{ref.inspect} to a commit" unless commit

      sha = commit.lines.last.strip
      (run("merge-base", sha, "HEAD") || sha).strip
    end

    # Yields a temporary directory holding `paths` as they stood at `commit`. A
    # path that did not exist then is left out.
    def checkout(commit, paths)
      Dir.mktmpdir("spec-guard") do |directory|
        present = paths.reject { |path| run("ls-tree", "--name-only", commit, "--", path).to_s.strip.empty? }
        extract(commit, present, directory) if present.any?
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

    def extract(commit, paths, directory)
      statuses = Open3.pipeline(["git", "-C", @root, "archive", "--format=tar", commit, "--", *paths],
                                ["tar", "-x", "-C", directory])
      raise Error, "could not read #{paths.join(', ')} at #{commit[0, 12]}" unless statuses.all?(&:success?)
    end
  end
end

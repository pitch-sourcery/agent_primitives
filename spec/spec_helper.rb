# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "stringio"
require "tmpdir"

require "spec_guard/cli"

# Builds an app in an empty directory: every example gets its own.
module AppHelpers
  attr_reader :app

  def project = SpecGuard::Project.new(app)

  def write(relative, body)
    path = File.join(app, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  def read(relative) = File.read(File.join(app, relative), encoding: "UTF-8")

  def delete(relative) = File.delete(File.join(app, relative))

  def capability(name, body) = write("docs/capabilities/#{name}.md", body)

  def git(*args)
    output, error, status = Open3.capture3("git", "-C", app, "-c", "commit.gpgsign=false", *args)
    raise "git #{args.join(' ')} failed: #{error}" unless status.success?

    output
  end

  def init_repository
    git "init", "--quiet"
    git "config", "user.email", "spec@example.test"
    git "config", "user.name", "Spec"
  end

  def commit(message = "baseline")
    git "add", "-A"
    git "commit", "--quiet", "--allow-empty", "--message", message
  end

  # Runs the command line in this process. Returns [exit code, stdout, stderr].
  def spec_guard(command, *arguments)
    out = StringIO.new
    err = StringIO.new
    status = SpecGuard::CLI.new([command, *arguments, "--path", app], out: out, err: err).run
    [status, out.string, err.string]
  end
end

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed
  config.include AppHelpers

  config.around do |example|
    Dir.mktmpdir("spec-guard-app") do |directory|
      @app = File.realpath(directory)
      example.run
    end
  end
end

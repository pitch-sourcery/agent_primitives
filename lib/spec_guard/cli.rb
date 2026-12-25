# frozen_string_literal: true

require "json"
require "optparse"
require_relative "../spec_guard"
require_relative "cli/output"
require_relative "cli/findings_report"
require_relative "cli/proofs_report"

module SpecGuard
  # The command line. `run` returns the exit code: 0 when all is well, 1 when a
  # check failed, 2 when the command could not run.
  class CLI
    OK = 0
    FAILED = 1
    ERROR = 2

    Command = Data.define(:arguments, :summary, :options) do
      def required = arguments.scan(/(?<!\[)\b[A-Z:]+\b(?!\])/).size
      def allowed = arguments.scan(/\b[A-Z:]+\b/).size
    end

    COMMANDS = {
      "diff" => Command.new("", "report the specs that a change removed or weakened", %i[base all strict format]),
      "tag" => Command.new("FILE:LINE [CLAUSE]", "guard the example on that line", %i[replace]),
      "check" => Command.new("", "check that every written clause is proven", %i[format]),
      "proofs" => Command.new("[SCOPE]", "list the examples that prove each clause", %i[since format]),
      "add" => Command.new("CAPABILITY TEXT", "write a new clause", %i[status why]),
      "plan" => Command.new("CLAUSE FILE TEXT", "plan a case that will prove a clause, as an empty example", []),
      "supersede" => Command.new("CLAUSE TEXT", "replace a clause, keeping the old one on record", %i[why]),
      "retire" => Command.new("CLAUSE", "withdraw a clause, keeping it on record", %i[why]),
      "reword" => Command.new("CLAUSE TEXT", "change a clause that is not merged yet", %i[why]),
      "remove" => Command.new("CLAUSE", "take out a clause that is not merged yet", %i[why]),
      "sync" => Command.new("[CAPABILITY]", "write each clause's `evaluations:` from the tags", []),
      "status" => Command.new("CAPABILITY STATUS", "set the status of a capability", %i[plan why]),
      "history" => Command.new("CAPABILITY TEXT", "add an entry to a capability's history", []),
      "version" => Command.new("", "print the version", [])
    }.freeze

    WRITERS = %w[tag add plan supersede retire reword remove sync status history].freeze

    OPTIONS = {
      base: ["--base REF", "compare with this revision (default: HEAD)"],
      all: ["--[no-]all", "cover every example, tagged or not"],
      strict: ["--strict", "exit 1 when there is anything to report"],
      since: ["--since REF", "only what is in spec files changed since this revision"],
      format: ["--format FORMAT", %w[text json], "text (default) or json"],
      replace: ["--replace CLAUSE", "take this clause off the example"],
      status: ["--status STATUS", "the status of a new capability (default: built)"],
      plan: ["--plan PATH", "the plan behind a planned or amending capability (optional)"],
      why: ["--why TEXT", "the reason, for the capability's history"]
    }.freeze

    def initialize(argv, out: $stdout, err: $stderr)
      # Clauses are written to UTF-8 files, whatever locale the shell runs in.
      @argv = argv.map { |argument| argument.dup.force_encoding(Encoding::UTF_8) }
      @err = err
      @output = Output.new(out)
    end

    def run
      name = @argv.shift
      case name
      when "help", "-h", "--help" then help
      when "-v", "--version" then version
      when *COMMANDS.keys then execute(name)
      else usage_error(name)
      end
    rescue OptionParser::InvalidOption => e
      failure("#{e.message} (put `--` before text that starts with a dash)")
    rescue Error, OptionParser::ParseError => e
      failure(e.message)
    rescue SystemStackError
      failure("a file is nested too deeply to read")
    rescue SystemCallError => e
      failure(e.message.sub(/ @ \S+/, ""))
    end

    private

    def failure(message)
      @err.puts "error: #{message}"
      ERROR
    end

    def execute(name)
      arguments, options = parse(name, COMMANDS.fetch(name))
      return OK if options[:help]
      return send(name, *arguments, **options) unless WRITERS.include?(name)

      # The project is read inside the lock, so that nothing is out of date.
      project.lock { send(name, *arguments, **options) }
    end

    def parse(name, command)
      raise Error, "an argument is not valid UTF-8" unless @argv.all?(&:valid_encoding?)

      options = {}
      parser = parser(name, command, options)
      arguments = parser.parse(@argv)
      if options[:help]
        @output.puts parser.help
        return [[], options]
      end
      raise Error, "missing argument: #{usage(name)}" if arguments.size < command.required
      raise Error, "unexpected argument: #{arguments[command.allowed]}" if arguments.size > command.allowed

      [arguments, options]
    end

    def parser(name, command, options)
      OptionParser.new("usage: #{usage(name)}") do |parser|
        parser.version = VERSION
        parser.separator "\n#{command.summary}\n\n"
        command.options.each { |option| parser.on(*OPTIONS.fetch(option)) { |value| options[option] = value } }
        parser.on("--path PATH", "the project root (default: the current directory)") { |path| @root = path }
        parser.on("-h", "--help", "print this help") { options[:help] = true }
      end
    end

    def usage(name) = "spec_guard #{name} #{COMMANDS.fetch(name).arguments}".strip

    def help
      @output.puts help_text
      OK
    end

    def usage_error(name)
      @err.puts "unknown command: #{name}" if name
      @err.puts help_text
      ERROR
    end

    def help_text
      rows = COMMANDS.map { |name, command| ["#{name} #{command.arguments}".strip, command.summary] }
      width = rows.map { |usage, _| usage.length }.max
      <<~TEXT
        usage: spec_guard <command> [options]

        #{rows.map { |usage, summary| "  #{usage.ljust(width)}  #{summary}" }.join("\n")}

        A clause is written `<capability>#I<n>`, such as orders#I2.
        `spec_guard <command> --help` lists the options of one command.
      TEXT
    end

    def project = @project ||= Project.new(File.absolute_path(@root || Dir.pwd))

    def print(lines)
      @output.puts lines
      OK
    end

    def diff(strict: false, format: "text", **)
      result = Diff.new(project, **).call
      FindingsReport.new(@output).diff(result, format: format)
      strict && !result.clean? ? FAILED : OK
    end

    def check(format: "text")
      result = Check.new(project).call
      FindingsReport.new(@output).check(result, format: format)
      result.ok? ? OK : FAILED
    end

    def proofs(scope = nil, since: nil, format: "text")
      ProofsReport.new(@output, Proofs.new(project, scope: scope, since: since).call).print(format: format)
      OK
    end

    def tag(place, clause = nil, replace: nil)
      path, line = place.match(/\A(.+):(\d+)\z/)&.captures
      raise Error, "#{place.inspect} is not a place: write FILE:LINE" if path.nil?

      print ExampleTagger.new(project).tag(relative(path), line.to_i, clause && Reference.parse!(clause),
                                           replace: replace && Reference.parse!(replace))
    end

    def plan(clause, path, text) = print(editor.plan(Reference.parse!(clause), relative(path), text))
    def add(capability, text, **) = print(editor.add(capability, text, **))
    def supersede(clause, text, **) = print(editor.supersede(Reference.parse!(clause), text, **))
    def retire(clause, **) = print(editor.retire(Reference.parse!(clause), **))
    def reword(clause, text, **) = print(editor.reword(Reference.parse!(clause), text, **))
    def remove(clause, **) = print(editor.remove(Reference.parse!(clause), **))
    def sync(capability = nil) = print(editor.sync(capability))

    def status(capability, status, plan: nil, **)
      print(editor.status(capability, status, plan: plan && relative(plan), **))
    end

    def history(capability, text) = print(editor.history(capability, text))
    def version = print(VERSION)

    def relative(path) = File.absolute_path(path, project.root).delete_prefix("#{project.root}/")

    def editor = CapabilityEditor.new(project)
  end
end

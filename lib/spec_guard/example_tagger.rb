# frozen_string_literal: true

module SpecGuard
  # Writes a tag into a spec file, on the example at a given line.
  class ExampleTagger
    # Arguments that show what they are.
    WRITTEN = [Prism::StringNode, Prism::InterpolatedStringNode, Prism::SymbolNode, Prism::InterpolatedSymbolNode,
               Prism::HashNode, Prism::KeywordHashNode].freeze

    CLASS = /\A(?:::)?(?:[A-Z]\w*::)*[A-Z]\w*[a-z]\w*\z/

    def initialize(project)
      @project = project
    end

    # Without a reference, guards the example or group with `guard: true`. The
    # reference can take the place of another one, `replace`.
    def tag(path, line, reference = nil, replace: nil)
      raise Error, "--replace needs a clause to put in the place of #{replace}" if replace && reference.nil?
      raise Error, "#{reference} is not an active clause" if reference && !@project.active?(reference)

      call = find(file(path), line, reference)
      ensure_named!(call, replace) if replace
      @replaced = replace.to_s
      source = File.read(@project.path(path), encoding: "UTF-8")
      save(path, reference ? link(source, call, reference) : guard(source, call))
      ["#{path}:#{call.line} “#{call.description}” is tagged #{reference || 'guard: true'}"]
    end

    private

    def ensure_named!(call, reference)
      names = call.clause_values.map(&:first)
      return if names.include?(reference.to_s)

      raise Error, "line #{call.line} does not name #{reference}, but #{names.empty? ? 'no clause' : names.join(', ')}"
    end

    def file(path)
      file = suite.file(path)
      raise Error, "#{path} does not exist" if file.nil?
      raise Error, "#{path} is not one of the specs: they end in _spec.rb, in #{specs}/" unless suite.include?(path)
      raise Error, "#{path} is not valid Ruby" unless file.valid?

      file
    end

    # The example around the line, or the group that opens on it. Only a plain
    # guard can go on a group.
    def find(file, line, reference)
      example = file.calls.find { |call| call.example? && covers?(call, line) }
      return own(file, example) if example

      group = file.calls.find { |call| call.group? && call.line == line }
      raise Error, "no example is at #{file.path}:#{line}" if group.nil?
      raise Error, "#{file.path}:#{line} is a group: tag the example that proves the clause" if reference

      group
    end

    # Options on `it_behaves_like` would go to the shared group as arguments.
    def own(file, example)
      return example unless example.inclusion?

      raise Error, "#{file.path}:#{example.line} runs a shared group: tag an example in that group, or guard the " \
                   "`describe` or `context` around this line"
    end

    def covers?(call, line) = line.between?(call.node.location.start_line, call.node.location.end_line)

    def guard(source, call)
      raise Error, "line #{call.line} is already tagged" if call.tags.any?

      insert(source, call, "guard: true")
    end

    # Adds the clause to the tag that is there. Clauses that are no longer active
    # come off, so this is also how to retag after `supersede`.
    def link(source, call, reference)
      raise Error, "line #{call.line} has more than one tag: edit it by hand" if call.tags.size > 1

      existing = call.tags.first
      return insert(source, call, "#{key}: \"#{reference}\"") if existing.nil?

      tag = "#{existing.key}: #{names(call, reference)}"
      return replace_flag(source, call, existing.node, tag) if existing.value.nil?

      location = existing.node.location
      replace(source, location.start_offset, location.length, tag)
    end

    def names(call, reference)
      names = (active_names(call) - [@replaced]) | [reference.to_s]
      names.one? ? "\"#{names.first}\"" : "%w[#{names.join(' ')}]"
    end

    # A bare `:guard` comes before the options, so what replaces it goes last.
    def replace_flag(source, call, flag, tag)
      before = call.node.arguments.arguments.take_while { |argument| !argument.equal?(flag) }.last
      start = before.location.end_offset
      replace(insert(source, call, tag), start, flag.location.end_offset - start, "")
    end

    def active_names(call)
      call.clause_values.map(&:first).select do |name|
        reference = Reference.parse(name)
        reference && @project.active?(reference)
      end
    end

    def insert(source, call, tag)
      arguments = call.node.arguments
      return add_option(source, arguments, tag) if arguments

      # RSpec takes the first argument as the description, so it must be there.
      opening = call.node.message_loc.end_offset
      closing = call.node.closing_loc&.end_offset || opening
      replace(source, opening, closing - opening, "(nil, #{tag})")
    end

    # RSpec reads only the last argument as options, so with braces it goes inside.
    def add_option(source, arguments, tag)
      last = arguments.arguments.last
      if hidden_options?(arguments.arguments)
        raise Error, "`#{last.slice}` may hold the options of this example: write the tag by hand"
      end

      braces = last.is_a?(Prism::HashNode) && arguments.arguments.size > 1
      return replace(source, arguments.location.end_offset, 0, ", #{tag}") unless braces
      return replace(source, last.opening_loc.end_offset, 0, " #{tag} ") if last.elements.empty?

      replace(source, last.elements.last.location.end_offset, 0, ", #{tag}")
    end

    # A variable, a method or a constant that is not a class. RSpec would no longer
    # read it as the options once a tag comes after it.
    def hidden_options?(arguments)
      last = arguments.drop(1).last
      !last.nil? && !WRITTEN.include?(last.class) && !CLASS.match?(last.slice)
    end

    def replace(source, offset, length, text) = source.dup.tap { |copy| copy.bytesplice(offset, length, text) }

    def save(path, source)
      raise Error, "#{path} was not changed: tag it by hand" unless SpecFile.new(path, source).valid?

      @project.write(path, source)
    end

    def key = @project.config.tag

    def specs = @project.config.specs

    def suite = @project.suite
  end
end

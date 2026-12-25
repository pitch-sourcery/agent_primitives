# frozen_string_literal: true

module SpecGuard
  # Writes a tag into a spec file, on the example at a given line.
  class ExampleTagger
    def initialize(project)
      @project = project
    end

    # Without a reference, guards the example or group with `guard: true`.
    def tag(path, line, reference = nil)
      file = @project.suite.file(path)
      raise Error, "#{path} does not exist" if file.nil?
      raise Error, "#{path} is not valid Ruby" unless file.valid?
      raise Error, "#{reference} is not an active clause" if reference && !@project.active?(reference)

      call = find(file, line, reference)
      source = File.read(@project.path(path), encoding: "UTF-8")
      save(path, reference ? link(source, call, reference) : guard(source, call))
      ["#{path}:#{call.line} is tagged #{reference || 'guard: true'}"]
    end

    private

    # The example around the line, or the group that opens on it. Only a plain
    # guard can go on a group.
    def find(file, line, reference)
      example = file.calls.find { |call| call.example? && covers?(call, line) }
      group = file.calls.find { |call| call.group? && call.line == line }
      raise Error, "#{file.path}:#{line} is a group: tag the example that proves the clause" if group && reference

      example || group || raise(Error, "no example is at #{file.path}:#{line}")
    end

    def covers?(call, line) = line.between?(call.node.location.start_line, call.node.location.end_line)

    def guard(source, call)
      raise Error, "line #{call.line} is already tagged" if call.tags.any?

      insert(source, call, "guard: true")
    end

    # Adds the clause to the tag that is there. Clauses that are no longer active
    # come off, so this is also how to retag after `supersede`.
    def link(source, call, reference)
      existing = call.tags.first
      return insert(source, call, "#{key}: \"#{reference}\"") if existing.nil?

      names = call.clause_values.map(&:first).select do |name|
        Reference.parse(name)&.then do |other|
          @project.active?(other)
        end
      end
      names |= [reference.to_s]
      value = names.one? ? "\"#{names.first}\"" : "%w[#{names.join(' ')}]"
      raise Error, "line #{call.line} has more than one tag: edit it by hand" if call.tags.size > 1

      name = existing.value ? existing.node.key.unescaped : existing.node.unescaped
      replace(source, existing.node.location.start_offset, existing.node.location.length, "#{name}: #{value}")
    end

    def insert(source, call, tag)
      arguments = call.node.arguments
      return replace(source, arguments.location.end_offset, 0, ", #{tag}") if arguments

      # RSpec takes the first argument as the description, so it must be there.
      opening = call.node.message_loc.end_offset
      closing = call.node.closing_loc&.end_offset || opening
      replace(source, opening, closing - opening, "(nil, #{tag})")
    end

    def replace(source, offset, length, text) = source.dup.tap { |copy| copy.bytesplice(offset, length, text) }

    def save(path, source)
      raise Error, "#{path} was not changed: tag it by hand" unless SpecFile.new(path, source).valid?

      File.write(@project.path(path), source)
    end

    def key = @project.config.tag
  end
end

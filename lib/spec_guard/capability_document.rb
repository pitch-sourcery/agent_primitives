# frozen_string_literal: true

require "yaml"

module SpecGuard
  # Edits the text of one capability doc line by line, so that comments, spacing
  # and everything the edit is not about stay as they were.
  class CapabilityDocument
    def self.build(name, status:)
      title = name.tr("_-", " ").capitalize
      new("---\nstatus: #{status}\nintent:\n---\n# #{title}\n\n## History\n")
    end

    def initialize(source)
      @source = source
    end

    def to_s = @source

    # Sets a key of the frontmatter, or removes it when the value is nil.
    def set(key, value)
      write(frontmatter, key, value, after: "status")
    end

    # Sets a key of one clause, or removes it when the value is nil.
    def set_clause(id, key, value)
      write(find_clause(id), key, value)
    end

    def add_clause(id, text)
      lines = ["  - id: #{id}", "    clause: #{scalar(text)}"]
      if clauses.any?
        margin = " " * (clauses.last.start_column - 2)
        lines = lines.map { |line| margin + line.delete_prefix("  ") }
        splice(last_line(clauses.last) + 1, 0, lines)
      else
        key, = pair(frontmatter, "intent")
        splice(key.start_line, 1, ["intent:", *lines])
      end
    end

    def remove_clause(id)
      node = find_clause(id)
      splice(node.start_line, last_line(node) - node.start_line + 1, [])
    end

    def add_history(entry)
      lines = @source.lines(chomp: true)
      heading = lines.index { |line| Capability::HISTORY_HEADING.match?(line) }
      heading ||= lines.push("", "## History").size - 1
      last = last_entry(lines, heading)
      lines.insert(last + 1, *("" if last == heading), "- #{entry}")
      join(lines)
    end

    private

    # The last line of the section that is not blank, or the heading itself.
    def last_entry(lines, heading)
      section = lines.drop(heading + 1).take_while { |line| !Capability::HEADING.match?(line) }
      heading + ((section.rindex { |line| !line.strip.empty? } || -1) + 1)
    end

    # Line numbers in the parsed YAML start at 0, below the opening `---`.
    def frontmatter
      yaml = Capability::FRONTMATTER.match(@source)[:yaml]
      root = YAML.parse(yaml).root
      raise Error, "cannot edit frontmatter in `{ … }` form" if [root, *clause_nodes(root)].any? { |node| flow?(node) }

      root
    end

    def clauses = clause_nodes(frontmatter)

    def find_clause(id) = clauses.find { |node| pair(node, "id").last.value == id }

    def clause_nodes(root)
      _, list = pair(root, "intent")
      list.is_a?(Psych::Nodes::Sequence) ? list.children : []
    end

    def flow?(node) = node.style == Psych::Nodes::Mapping::FLOW

    def pairs(mapping) = mapping.children.each_slice(2).to_a

    def write(mapping, key, value, after: nil)
      name, current = pair(mapping, key)
      return if name.nil? && value.nil?

      new_lines = value.nil? ? [] : render(key, value, " " * mapping.start_column)
      return splice(name.start_line, last_line(current, name) - name.start_line + 1, new_lines) if name

      anchor, last = pair(mapping, after) || pairs(mapping).last
      splice(last_line(last, anchor) + 1, 0, new_lines)
    end

    def pair(mapping, key) = pairs(mapping).find { |name, _| name.value == key }

    def render(key, value, margin)
      return ["#{margin}#{key}: #{value}"] if value.is_a?(Date)
      return ["#{margin}#{key}:", *value.map { |item| "#{margin}  - #{scalar(item)}" }] if value.is_a?(Array)

      ["#{margin}#{key}: #{scalar(value)}"]
    end

    def scalar(text) = YAML.dump(text, line_width: -1).delete_prefix("--- ").chomp

    # The last line a node takes up. Psych ends a block node on the line after it.
    def last_line(node, key = node)
      return last_line(node.children.last, node.children[-2] || key) if block?(node)
      # An empty value has no position of its own.
      return key.start_line if node.is_a?(Psych::Nodes::Scalar) && node.value.empty?

      node.end_column.zero? && node.end_line > node.start_line ? node.end_line - 1 : node.end_line
    end

    def block?(node)
      (node.is_a?(Psych::Nodes::Mapping) && !flow?(node)) ||
        (node.is_a?(Psych::Nodes::Sequence) && node.style != Psych::Nodes::Sequence::FLOW)
    end

    # `at` counts from the first line of YAML, so 0 is line 2 of the file.
    def splice(at, length, new_lines)
      lines = @source.lines(chomp: true)
      lines[at + 1, length] = new_lines
      join(lines)
    end

    def join(lines)
      newline = @source.include?("\r\n") ? "\r\n" : "\n"
      @source = lines.map { |line| line + newline }.join
    end
  end
end

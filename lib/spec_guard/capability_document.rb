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
      clause = clauses.find { |node| pairs(node).any? { |name, child| name.value == "id" && child.value == id } }
      write(clause, key, value)
    end

    def add_clause(id, text)
      lines = ["  - id: #{id}", "    clause: #{scalar(text)}"]
      if clauses.any?
        margin = " " * (clauses.last.start_column - 2)
        lines = lines.map { |line| margin + line.delete_prefix("  ") }
        splice(last_line(clauses.last) + 1, 0, lines)
      else
        key, = pairs(frontmatter).find { |name, _| name.value == "intent" }
        splice(key.start_line, 1, ["intent:", *lines])
      end
    end

    def add_history(entry)
      lines = @source.lines(chomp: true)
      start = lines.index { |line| Capability::HISTORY_HEADING.match?(line) }
      if start.nil?
        lines.pop while lines.last&.strip&.empty?
        lines.push("", "## History", "", "- #{entry}")
      else
        finish = ((start + 1)...lines.size).find { |index| Capability::HEADING.match?(lines[index]) } || lines.size
        finish -= 1 while lines[finish - 1].strip.empty?
        lines.insert(finish, *("" if finish == start + 1), "- #{entry}")
      end
      join(lines)
    end

    private

    # Line numbers in the parsed YAML start at 0, below the opening `---`.
    def frontmatter
      yaml = Capability::FRONTMATTER.match(@source)[:yaml]
      root = YAML.parse(yaml).root
      raise Error, "cannot edit frontmatter in `{ … }` form" if [root, *clause_nodes(root)].any? { |node| flow?(node) }

      root
    end

    def clauses = clause_nodes(frontmatter)

    def clause_nodes(root)
      _, list = pairs(root).find { |name, _| name.value == "intent" }
      list.is_a?(Psych::Nodes::Sequence) ? list.children : []
    end

    def flow?(node) = node.style == Psych::Nodes::Mapping::FLOW

    def pairs(mapping) = mapping.children.each_slice(2).to_a

    def write(mapping, key, value, after: nil)
      name, current = pairs(mapping).find { |candidate, _| candidate.value == key }
      new_lines = value.nil? ? [] : render(key, value, " " * mapping.children.first.start_column)
      return splice(name.start_line, last_line(current, name) - name.start_line + 1, new_lines) if name
      return if value.nil?

      anchor = pairs(mapping).find { |candidate, _| candidate.value == after } || pairs(mapping).last
      splice(last_line(anchor.last, anchor.first) + 1, 0, new_lines)
    end

    def render(key, value, margin)
      return ["#{margin}#{key}: #{value}"] if value.is_a?(Date)
      return ["#{margin}#{key}:", *value.map { |item| "#{margin}  - #{scalar(item)}" }] if value.is_a?(Array)

      ["#{margin}#{key}: #{scalar(value)}"]
    end

    def scalar(text) = YAML.dump(text, line_width: -1).delete_prefix("--- ").chomp

    # The last line a node takes up. Psych ends a block node on the line after it.
    def last_line(node, key = node)
      if node.is_a?(Psych::Nodes::Mapping) && !flow?(node)
        return last_line(node.children.last,
                         node.children[-2] || key)
      end
      if node.is_a?(Psych::Nodes::Sequence) && node.style != Psych::Nodes::Sequence::FLOW
        return last_line(node.children.last)
      end
      return key.start_line if node.is_a?(Psych::Nodes::Scalar) && node.value.empty?

      node.end_column.zero? && node.end_line > node.start_line ? node.end_line - 1 : node.end_line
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

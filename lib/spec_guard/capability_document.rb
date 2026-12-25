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

    # YAML ends a line at each of these, and Ruby does not.
    ODD_LINE_BREAK = /\r(?!\n)|[\u0085\u2028\u2029]/

    # The ids and keys that were edited. The rest must read as it did.
    attr_reader :touched

    def initialize(source)
      @source = source
      @touched = []
    end

    def to_s = @source

    # Sets a key of the frontmatter, or removes it when the value is nil.
    def set(key, value)
      @touched << key
      write(frontmatter, key, value, after: "status")
    end

    # Sets a key of one clause, or removes it when the value is nil.
    def set_clause(id, key, value)
      @touched << id
      write(find_clause(id), key, value)
    end

    def add_clause(id, text)
      @touched << id
      return add_first_clause(id, text) if clauses.empty?

      last = clauses.last
      splice(last_line(last) + 1, 0,
             ["#{opening(last)}id: #{id}", "#{' ' * last.start_column}clause: #{scalar(text)}"])
    end

    def remove_clause(id)
      @touched << id
      cut(find_clause(id))
    end

    def add_history(entry)
      lines = @source.lines(chomp: true)
      heading = lines.index { |line| Capability::HISTORY_HEADING.match?(line) }
      if heading.nil?
        insert(lines.size, ["", "## History", "", "- #{entry}"])
      else
        last = last_entry(lines, heading)
        insert(last + 1, [*("" if last == heading), "- #{entry}"])
      end
    end

    private

    def add_first_clause(id, text)
      key, = pair(frontmatter, "intent")
      splice(key.start_line, 1, ["intent:", "  - id: #{id}", "    clause: #{scalar(text)}"])
    end

    # What stands before the first key of a list item, such as `  - `.
    def opening(node) = @source.lines[node.start_line + 1][0, node.start_column]

    # The last line of the section that is not blank, or the heading itself.
    def last_entry(lines, heading)
      section = lines.drop(heading + 1).take_while { |line| !Capability::HEADING.match?(line) }
      heading + ((section.rindex { |line| !line.strip.empty? } || -1) + 1)
    end

    # Line numbers in the parsed YAML start at 0, below the opening `---`.
    def frontmatter
      yaml = Capability::FRONTMATTER.match(@source)[:yaml]
      raise Error, "cannot edit frontmatter with an unusual line break in it" if ODD_LINE_BREAK.match?(yaml)

      root = YAML.parse(yaml).root
      raise Error, "cannot edit frontmatter in `{ … }` form" if [root, *clause_nodes(root)].any? { |node| flow?(node) }

      root
    rescue Psych::Exception => e
      raise Error, "cannot edit this frontmatter, so make the edit by hand (#{e.message})"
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
      lines = value.nil? ? [] : render(key, value, " " * mapping.start_column)
      return replace(name, current, value, lines) if name
      return if value.nil?

      anchor, last = pair(mapping, after) || pairs(mapping).last
      splice(last_line(last, anchor) + 1, 0, lines)
    end

    def replace(name, current, value, lines)
      return write_list(current, value) if lines.size > 1 && list?(current)

      margin = opening(name)
      splice(name.start_line, last_line(current, name) - name.start_line + 1, lines)
      return if margin.strip.empty?

      # The first key of a clause shares its line with the `- ` of the list, which
      # goes to what takes its place.
      rows = @source.lines
      rows[name.start_line + 1][0, margin.size] = margin
      @source = rows.join
    end

    def list?(node) = node.is_a?(Psych::Nodes::Sequence) && block?(node) && node.children.all?(Psych::Nodes::Scalar)

    # Takes out and adds only what differs, so that comments between the items stay.
    def write_list(node, value)
      items = node.children
      kept = items.uniq(&:value).select { |item| value.include?(item.value) }
      added = (value - kept.map(&:value)).map { |item| opening(items.first) + scalar(item) }
      splice(last_line(items.last) + 1, 0, added)
      (items - kept).reverse_each { |item| cut(item) }
    end

    def cut(node) = splice(node.start_line, last_line(node) - node.start_line + 1, [])

    def pair(mapping, key) = pairs(mapping).find { |name, _| name.value == key }

    def render(key, value, margin)
      return ["#{margin}#{key}: #{value}"] if value.is_a?(Date)
      return ["#{margin}#{key}:", *value.map { |item| "#{margin}  - #{scalar(item)}" }] if value.is_a?(Array)

      ["#{margin}#{key}: #{scalar(value)}"]
    end

    # Psych escapes emoji, which YAML does not ask for.
    def scalar(text)
      yaml = YAML.dump(text, line_width: -1).delete_prefix("--- ").chomp
      return yaml unless yaml.start_with?('"')

      yaml.gsub(/\\\\|\\U(\h{8})/) { |match| Regexp.last_match[1] ? [Regexp.last_match[1].hex].pack("U") : match }
    end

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
    def splice(at, length, new_lines) = insert(at + 1, new_lines, length)

    # Each line keeps its own ending, and a new one gets that of the first line.
    def insert(at, new_lines, length = 0)
      lines = @source.lines
      newline = lines.first.end_with?("\r\n") ? "\r\n" : "\n"
      lines[-1] += newline unless lines.last.end_with?("\n")
      lines[at, length] = new_lines.map { |line| line + newline }
      @source = lines.join
    end
  end
end

# frozen_string_literal: true

module SpecGuard
  # Small text helpers shared by the messages and the printed reports.
  module Wording
    EXCERPT = 70

    module_function

    def count(number, noun, plural = "#{noun}s") = "#{number} #{number == 1 ? noun : plural}"

    def list(words) = words.size < 2 ? words.join : "#{words[..-2].join(', ')} and #{words.last}"

    def one_line(text) = text.to_s.split(/[[:space:]\u0085]+/).reject(&:empty?).join(" ")

    def excerpt(text)
      line = one_line(text)
      line.length > EXCERPT ? "#{line[0, EXCERPT - 1]}…" : line
    end
  end
end

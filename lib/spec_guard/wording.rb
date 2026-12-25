# frozen_string_literal: true

module SpecGuard
  # Small text helpers shared by the messages and the printed reports.
  module Wording
    module_function

    def count(number, noun, plural = "#{noun}s") = "#{number} #{number == 1 ? noun : plural}"

    def one_line(text) = text.to_s.split.join(" ")

    def excerpt(text, limit: 70)
      line = one_line(text)
      line.length > limit ? "#{line[0, limit - 1]}…" : line
    end
  end
end

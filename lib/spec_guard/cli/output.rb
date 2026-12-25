# frozen_string_literal: true

module SpecGuard
  class CLI
    # Where reports are printed. Colour is only for a person: a terminal, with
    # NO_COLOR not set.
    class Output
      CODES = { red: 31, yellow: 33, bold: 1 }.freeze

      def initialize(io)
        @io = io
        @colour = io.respond_to?(:tty?) && io.tty? && ENV["NO_COLOR"].to_s.empty?
      end

      def puts(...) = @io.puts(...)

      def json(data) = puts(JSON.pretty_generate(data))

      def paint(text, colour) = @colour ? "\e[#{CODES.fetch(colour)}m#{text}\e[0m" : text
    end
  end
end

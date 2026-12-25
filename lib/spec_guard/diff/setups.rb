# frozen_string_literal: true

module SpecGuard
  class Diff
    # What a change did to the setup of examples that are still there. One change
    # to a `let` can reach dozens of examples, so it is reported once, where it is.
    class Setups
      # `label` changed for one example: `was` and `now` are its definitions.
      Change = Data.define(:label, :was, :now, :path) do
        def lost = was.sum(&:assertions) - now.sum(&:assertions)

        # The same for every example that the change reaches.
        def key = [path, label, was.map(&:line), now.map(&:line)]
      end

      # `pairs` holds each old example with what it became.
      def initialize(pairs)
        @pairs = pairs.uniq.reject { |old, new| new.nil? || old.unwritten? || new.unwritten? }
      end

      # A changed setup counts for a guarded example. For the rest, only a loss of
      # assertions does.
      def findings
        reached = Hash.new { |all, key| all[key] = [] }
        @pairs.each do |old, new|
          changes(old, new).each { |change| reached[[change.key, weaker?(change, old, new)]] << [change, old] }
        end
        reached.filter_map { |(_, weaker), found| finding(found, weaker) }
      end

      private

      def changes(old, new)
        gone = beyond(old.setup, new.setup)
        added = beyond(new.setup, old.setup)
        found = (gone + added).map(&:label).uniq.map do |label|
          was, now = [gone, added].map { |list| list.select { |definition| definition.label == label } }
          Change.new(label: label, was: was, now: now, path: new.path)
        end
        certain = found.select { |change| certain?(change) }
        # With the same code and no other cause, a definition that came or went
        # took over a name from somewhere else.
        certain.empty? && old.digest == new.digest ? found : certain
      end

      # A `let` that came or went is mostly the result of another change, unless it
      # applies whatever the example says, or took assertions with it.
      def certain?(change)
        (change.was.any? && change.now.any?) || (change.was + change.now).any?(&:applies_to_all?) ||
          change.lost.positive?
      end

      # The definitions in `list` that have no equal in `others`.
      def beyond(list, others)
        rest = others.map { |definition| [definition.label, definition.text] }
        list.reject do |definition|
          index = rest.index([definition.label, definition.text])
          rest.delete_at(index) if index
        end
      end

      def weaker?(change, old, new) = change.lost.positive? && old.assertions > new.assertions

      def finding(found, weaker)
        change = found.first.first
        examples = found.map(&:last)
        guarded = examples.count(&:guarded?)
        return if guarded.zero? && !weaker

        at = change.now.first || change.was.first
        Finding.new(severity: :notice, path: change.path, line: at.line, column: at.column,
                    code: weaker ? "setup/weakened" : "setup/changed",
                    message: "#{change.label} #{verb(change, weaker)}: #{reach(guarded, examples.size, weaker)}")
      end

      def verb(change, weaker)
        return "lost #{Wording.count(change.lost, 'assertion')}" if weaker
        return "is new" if change.was.empty?

        change.now.empty? ? "is gone" : "changed"
      end

      def reach(guarded, all, weaker)
        number, noun = weaker ? [all, "example"] : [guarded, "guarded example"]
        "#{Wording.count(number, noun)} #{number == 1 ? 'depends' : 'depend'} on it"
      end
    end
  end
end

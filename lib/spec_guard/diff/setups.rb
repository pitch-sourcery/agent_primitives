# frozen_string_literal: true

module SpecGuard
  class Diff
    # What a change did to the setup of examples that are still there. One change
    # to a `let` can reach dozens of examples, so it is reported once, where it is.
    class Setups
      # `label` changed for one example: `was` and `now` are its definitions.
      Change = Data.define(:label, :was, :now, :path) do
        def lost_assertions = was.sum(&:assertions) - now.sum(&:assertions)

        # How many cases it ran and runs, or nil when that is not known.
        def cases = [was, now].map { |list| list.map(&:cases).then { |cases| cases.inject(1, :*) if cases.all? } }

        # The same for every example that the change reaches.
        def key = [path, label, was.map(&:line), now.map(&:line)]
      end

      # `pairs` holds each old example with what it became, from one suite to another.
      def initialize(pairs, before, after)
        @pairs = pairs.uniq.reject { |old, new| new.nil? || old.unwritten? || new.unwritten? }
        @before = before
        @after = after
        @differences = {}
        @alike = {}
      end

      # A changed setup counts for a guarded example. For the rest, only a loss does:
      # of assertions, of cases in a loop, or of a run that was certain.
      def findings
        reached = Hash.new { |all, key| all[key] = [] }
        @pairs.each do |old, new|
          changes(old, new).each { |change| reached[[change.key, loss(change, old, new)]] << [change, old] }
        end
        reached.filter_map { |(_, loss), found| finding(found, loss) }
      end

      private

      def changes(old, new)
        was, now = [old, new].map { |example| example.setup.group_by(&:label) }
        found = (was.keys | now.keys).filter_map do |label|
          difference(label, was.fetch(label, []), now.fetch(label, []), (now.key?(label) ? new : old).path)
        end
        certain = found.select { |change| certain?(change, old, new) }
        # With the same code and no other cause, a definition that came or went
        # took over a name from somewhere else.
        certain.empty? && old.digest == new.digest ? found : certain
      end

      # A `let` that came or went is mostly the result of another change, unless it
      # applies whatever the example says, or something was lost with it.
      def certain?(change, old, new)
        (change.was.any? && change.now.any?) || (change.was + change.now).any?(&:always?) ||
          !loss(change, old, new).nil?
      end

      # Most examples in a file share their setup, so each answer is kept.
      def difference(label, was, now, path)
        @differences.fetch([label, was, now, path]) do |key|
          @differences[key] = compare(label, was, now, path)
        end
      end

      # When only the order changed, that is a change to all of them.
      def compare(label, was, now, path)
        return if was.map(&:text) == now.map(&:text)

        gone = beyond(was, now)
        added = beyond(now, was)
        if gone.empty? && added.empty?
          gone = was
          added = now
        end
        Change.new(label: label, was: gone, now: added, path: path) unless gone.empty? && added.all?(&:growth?)
      end

      # The definitions in `list` that have no equal in `others`.
      def beyond(list, others)
        rest = others.map(&:text)
        list.reject do |definition|
          index = rest.index(definition.text)
          rest.delete_at(index) if index
        end
      end

      # What the example lost with the change, in words, or nil.
      def loss(change, old, new)
        lost = change.lost_assertions
        return "lost #{Wording.count(lost, 'assertion')}" if lost.positive? && old.assertions > new.assertions
        # An example that is skipped now is reported itself.
        return if old.skipped? || new.skipped?

        lost = lost_cases(change, old, new)
        return "lost #{Wording.count(lost, 'case')}" if lost.positive?

        "can now skip" if new.skips > old.skips && change.now.any? { |definition| new.skippable?(definition) }
      end

      # One loop can be split in two, so every example that does the same counts.
      def lost_cases(change, old, new)
        was, now = change.cases
        return 0 unless was && now && was > now

        before = cases_of(@before, old)
        after = cases_of(@after, new)
        return [before - after, 0].max if before && after

        change.was.any? && change.now.any? ? was - now : 0
      end

      def cases_of(suite, example)
        alike = @alike[[suite, example.path]] ||= suite.file(example.path).examples.group_by(&:digest)
        cases = alike.fetch(example.digest).map(&:cases)
        cases.sum if cases.all?
      end

      def finding(found, loss)
        change = found.first.first
        examples = found.map(&:last)
        guarded = examples.count(&:guarded?)
        return if guarded.zero? && loss.nil?

        at = change.now.first || change.was.first
        Finding.new(severity: :notice, path: change.path, line: at.line, column: at.column,
                    code: loss ? "setup/weakened" : "setup/changed",
                    message: "#{change.label} #{loss || verb(change)}: #{reach(guarded, examples.size, loss)}")
      end

      def verb(change)
        return "is new" if change.was.empty?

        change.now.empty? ? "is gone" : "changed"
      end

      def reach(guarded, all, loss)
        number, noun = loss ? [all, "example"] : [guarded, "guarded example"]
        "#{Wording.count(number, noun)} #{number == 1 ? 'depends' : 'depend'} on it"
      end
    end
  end
end

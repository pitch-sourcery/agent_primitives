# frozen_string_literal: true

require_relative "setups"

module SpecGuard
  class Diff
    # What a change did to the examples, and to the setup they depend on.
    class Examples
      # How to tell what an example became, surest first: the same code, then the
      # same name, then the same body under a new name. A one-liner has no name, so
      # it is known by its group.
      TRAITS = [%i[digest place], %i[digest], %i[name place], %i[name], %i[body], %i[nameless_place]].freeze

      def initialize(before, after)
        @before = before.suite
        @after = after.suite
        @project = after
        @pairs = []
      end

      # Any change to a guarded example counts. With `all`, so does a loss in the
      # rest of the suite.
      def findings(all: false)
        found = standalone + linked
        found += unguarded if all
        found + Setups.new(@pairs).findings + unreadable
      end

      private

      # Examples guarded with `guard: true`. One that moved whole to another file,
      # or that now names a clause as well, is still guarded.
      def standalone
        now = @after.examples.group_by(&:path)
        arrivals = added(@before.examples, @after.examples)
        changed(@before.examples.select(&:standalone?)).flat_map do |path, was|
          candidates = now.fetch(path, []).reject { |example| !example.standalone? && linked_before?(example) }
          compare(settle(pair(was, candidates), arrivals)) do |old|
            "the guarded example “#{Wording.excerpt(old.title)}”"
          end
        end
      end

      # Examples that prove a clause, compared file by file. Proof of a clause
      # that is no longer active is no longer owed.
      def linked
        @before.proofs.select { |reference, _| @project.active?(reference) }.flat_map do |reference, examples|
          now = @after.proofs[reference].group_by(&:path)
          changed(examples).flat_map do |path, was|
            compare(pair(was, now.fetch(path, []))) do |old|
              "“#{Wording.excerpt(old.title)}”, which proves #{reference},"
            end
          end
        end
      end

      # The rest of the suite. An edit is everyday work, so only a loss counts. One
      # that shares neither name nor code with an old example did not replace it.
      def unguarded
        now = everything(@after).group_by(&:path)
        arrivals = added(everything(@before), everything(@after))
        notices = changed(@before.unguarded).flat_map do |path, was|
          candidates = now.fetch(path, []).reject { |example| example.guarded? && guarded_before?(example) }
          compare(settle(match(was, candidates), arrivals)) { |old| "“#{Wording.excerpt(old.title)}”" }
        end
        notices.reject { |notice| notice.code == "proof/changed" }
      end

      # Grouped by file, without the files that read the same as before.
      def changed(examples)
        examples.group_by(&:path).reject { |path, _| @after.same?(@before, path) }
      end

      def everything(suite) = suite.examples + suite.unguarded

      # Whether an example of this name or code was already there with its tag, and
      # so is not what another example became.
      def linked_before?(example)
        @linked_before ||= @before.examples.reject(&:standalone?).group_by(&:path)
        known?(example, @linked_before)
      end

      def guarded_before?(example)
        @guarded_before ||= @before.examples.group_by(&:path)
        known?(example, @guarded_before)
      end

      def known?(example, earlier)
        earlier.fetch(example.path, []).any? { |old| old.digest == example.digest || old.name == example.name }
      end

      # Examples that were not in their file before.
      def added(was, now)
        places = changed(was).values.flatten.to_set { |example| [example.path, example.digest] }
        now.reject do |example|
          @after.same?(@before, example.path) || places.include?([example.path, example.digest])
        end
      end

      # Looks for the missing ones in other files. Each arrival stands for one.
      def settle(pairs, arrivals)
        pairs.map do |old, new|
          index = arrivals.index { |other| other.digest == old.digest && other.path != old.path } if new.nil?
          [old, index ? arrivals.delete_at(index) : new]
        end
      end

      # Matches each example with what it became. What is left is matched in order,
      # so that a rewrite of a guarded example reads as a change.
      def pair(was, now)
        pairs = match(was, now)
        remaining = now - pairs.map(&:last)
        pairs.map { |old, new| [old, new || remaining.shift] }
      end

      # An example with no match is paired with nil.
      def match(was, now)
        remaining = now.dup
        pairs = {}.compare_by_identity
        TRAITS.each do |traits|
          was.each do |old|
            next if pairs.key?(old) || (sought = values(old, traits)).any?(&:nil?)

            index = remaining.index { |new| values(new, traits) == sought }
            pairs[old] = remaining.delete_at(index) if index
          end
        end
        was.map { |old| [old, pairs[old]] }
      end

      def values(example, traits) = traits.map { |trait| example.public_send(trait) }

      def compare(pairs)
        @pairs.concat(pairs)
        pairs.filter_map { |old, new| describe(old, new, yield(old)) }
      end

      def describe(old, new, subject)
        return removed(old, subject) if new.nil?
        return notice(new, "proof/skipped", "#{subject} is now skipped") if new.skipped? && !old.skipped?
        # Writing a planned example is what was asked for.
        return if new.digest == old.digest || old.unwritten?

        lost = [old.own_assertions - new.own_assertions, old.assertions - new.assertions].min
        return notice(new, "proof/weakened", "#{subject} lost #{Wording.count(lost, 'assertion')}") if lost.positive?

        notice(new, "proof/changed", "#{subject} changed: confirm it can still fail for the same reason")
      end

      def removed(old, subject)
        file = @after.file(old.path)
        Finding.new(severity: :notice, path: old.path, line: file ? old.line : 1, code: "proof/removed",
                    message: "#{subject} #{loss(old, file)}")
      end

      def loss(old, file)
        return "is no longer watched: `specs:` is now #{@project.config.specs}" if file && !@after.include?(old.path)
        return "is now left out with `guard: false`" if
          file&.examples&.any? { |example| example.exempt? && example.digest == old.digest }

        "is gone from this file#{', or lost its tag' if old.guarded?}"
      end

      # Files that were compared, but only as far as they could be read.
      def unreadable
        files = @pairs.map { |old, _| old.path }.uniq.filter_map { |path| @after.file(path) }
        files.flat_map(&:findings).select { |finding| finding.code == "spec/invalid" }
             .map { |finding| finding.with(severity: :notice) }
      end

      def notice(example, code, message)
        Finding.new(severity: :notice, path: example.path, line: example.line, message: message, code: code)
      end
    end
  end
end

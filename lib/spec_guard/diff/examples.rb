# frozen_string_literal: true

require_relative "matching"
require_relative "setups"

module SpecGuard
  class Diff
    # What a change did to the examples, and to the setup they depend on.
    class Examples
      def initialize(before, after)
        @earlier = before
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
        found + Setups.new(@pairs, @before, @after).findings + focused + unreadable
      end

      private

      # Examples that prove no written clause. One that moved whole to another file,
      # or that now names a clause as well, is still guarded.
      def standalone
        now = @after.examples.group_by(&:path)
        arrivals = added(@before.examples, @after.examples)
        changed(@before.examples.select { |example| unlinked?(example) }).flat_map do |path, was|
          candidates = now.fetch(path, []).reject { |example| !example.standalone? && linked_before?(example) }
          compare(Matching.moved(Matching.in_order(was, candidates), arrivals)) do |old|
            "the guarded example “#{Wording.excerpt(old.title)}”"
          end
        end
      end

      # Guarded with `guard: true`, or with a clause that is not written in any doc.
      def unlinked?(example) = example.references.none? { |name| @project.clause(name) || @earlier.clause(name) }

      # Examples that prove a clause. One that proves several is reported once, with
      # each clause that the change matters to.
      def linked
        clauses = proof_pairs.group_by(&:first).transform_values { |found| found.map(&:last) }
        compare(clauses.keys) do |old, new|
          "“#{Wording.excerpt(old.title)}”, which proves #{Wording.list(old.references & clauses[[old, new]])},"
        end
      end

      # Each such example with what became of it, for each clause. Proof of a clause
      # that is no longer active is no longer owed.
      def proof_pairs
        @before.proofs.select { |reference, _| @project.active?(reference) }.flat_map do |reference, examples|
          now = @after.proofs[reference].group_by(&:path)
          changed(examples).flat_map do |path, was|
            Matching.in_order(was, now.fetch(path, [])).map { |pair| [pair, reference] }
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
          compare(Matching.moved(Matching.alike(was, candidates), arrivals)) { |old| "“#{Wording.excerpt(old.title)}”" }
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
        @linked_before ||= @before.examples.reject { |old| unlinked?(old) }.group_by(&:path)
        known?(example, @linked_before)
      end

      def guarded_before?(example)
        @guarded_before ||= @before.examples.group_by(&:path)
        known?(example, @guarded_before)
      end

      def known?(example, earlier)
        earlier.fetch(example.path, []).any? { |old| old.digest == example.digest || old.name == example.name }
      end

      # Examples that were not in their file before, by what they do.
      def added(was, now)
        places = changed(was).values.flatten.to_set { |example| [example.path, example.digest] }
        found = now.reject do |example|
          @after.same?(@before, example.path) || places.include?([example.path, example.digest])
        end
        found.group_by(&:digest)
      end

      def compare(pairs)
        @pairs.concat(pairs)
        pairs.filter_map { |old, new| describe(old, new, yield(old, new)) }
      end

      def describe(old, new, subject)
        return removed(old, subject) if new.nil?

        code, message = stopped(old, new) || edited(old, new)
        return if code.nil?

        Finding.new(severity: :notice, path: new.path, line: new.line, code: code, message: "#{subject} #{message}")
      end

      # How an example that ran before no longer does, or nil.
      def stopped(old, new)
        return if old.skipped?
        return ["proof/skipped", "is now skipped"] if new.skipped?
        return ["proof/skipped", "can now be skipped"] if new.own_skips > old.own_skips && new.skips > old.skips

        group = @after.unused_group(new)
        return if group.nil? || @before.unused_group(old)

        ["proof/unused", "is now in the shared group “#{group}”, which no spec runs"]
      end

      # How its code differs, or nil. Writing a planned example is what was asked for.
      def edited(old, new)
        return if new.digest == old.digest || old.unwritten?
        return ["proof/weakened", "is now empty"] if new.unwritten?

        lost = [old.own_assertions - new.own_assertions, old.assertions - new.assertions].min
        return ["proof/weakened", "lost #{Wording.count(lost, 'assertion')}"] if lost.positive?

        ["proof/changed", "changed: confirm it can still fail for the same reason"]
      end

      def removed(old, subject)
        file = @after.file(old.path)
        Finding.new(severity: :notice, path: old.path, line: file ? old.line : 1, code: "proof/removed",
                    message: "#{subject} #{loss(old, file)}")
      end

      def loss(old, file)
        return "is no longer watched: `specs:` is now #{@project.config.specs}" if file && !@after.include?(old.path)

        same = file ? file.examples.select { |example| example.digest == old.digest } : []
        return "is now left out with `guard: false`" if same.any?(&:exempt?)

        "is gone from this #{same_line?(old, same) ? 'group' : 'file'}#{', or lost its tag' if old.guarded?}"
      end

      # The same line can be there for something else.
      def same_line?(old, same) = old.name && same.any? { |example| example.guarded? == old.guarded? }

      # With a common setting, RSpec then runs nothing else.
      def focused
        was = @before.focused.map { |_, call| call.description }.tally
        added = @after.focused.reject do |_, call|
          was[call.description] = was.fetch(call.description, 0) - 1
          was[call.description] >= 0
        end
        added.map do |path, call|
          Finding.new(severity: :notice, path: path, line: call.line, code: "spec/focused",
                      message: "“#{Wording.excerpt(call.description || call.name)}” is now focused, so the other " \
                               "examples may not run")
        end
      end

      # Files that were compared, but only as far as they could be read.
      def unreadable
        files = @pairs.map { |old, _| old.path }.uniq.filter_map { |path| @after.file(path) }
        files.flat_map(&:findings).select { |finding| finding.code == "spec/invalid" }
             .map { |finding| finding.with(severity: :notice) }
      end
    end
  end
end

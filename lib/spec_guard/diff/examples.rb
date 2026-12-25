# frozen_string_literal: true

module SpecGuard
  class Diff
    # What a change did to the guarded examples.
    class Examples
      def initialize(before, after)
        @before = before.suite
        @after = after.suite
        @project = after
      end

      # The guarded examples: any change to them counts.
      def findings = standalone + linked

      # The rest of the suite. An edit is everyday work, so only a loss counts. One
      # that shares neither name nor code with an old example did not replace it.
      def unguarded
        now = everything(@after).group_by(&:path)
        notices = @before.unguarded.group_by(&:path).flat_map do |path, was|
          candidates = now.fetch(path, []).reject { |example| example.guarded? && guarded_before?(example) }
          match(was, candidates).filter_map do |old, new|
            describe(old, new || moved(old, arrivals), "“#{Wording.excerpt(old.title)}”")
          end
        end
        notices.reject { |notice| notice.code == "proof/changed" }
      end

      private

      def everything(suite) = suite.examples + suite.unguarded

      # Examples guarded with `guard: true`. One that moved whole to another file,
      # or that now names a clause as well, is still guarded.
      def standalone
        now = @after.examples.group_by(&:path)
        @before.examples.select(&:standalone?).group_by(&:path).flat_map do |path, was|
          candidates = now.fetch(path, []).reject { |example| !example.standalone? && linked_before?(example) }
          pair(was, candidates).filter_map do |old, new|
            describe(old, new || moved(old, guarded_arrivals), "the guarded example “#{Wording.excerpt(old.title)}”")
          end
        end
      end

      # Whether an example of this name or code was already there with its tag, and
      # so is not what another example became.
      def linked_before?(example)
        @linked_before ||= @before.examples.reject(&:standalone?).group_by(&:path)
        same?(example, @linked_before)
      end

      def guarded_before?(example)
        @guarded_before ||= @before.examples.group_by(&:path)
        same?(example, @guarded_before)
      end

      def same?(example, earlier)
        earlier.fetch(example.path, []).any? { |old| old.digest == example.digest || old.name == example.name }
      end

      def moved(old, arrivals)
        arrivals.find { |example| example.digest == old.digest && example.path != old.path }
      end

      # Examples that were not in their file before.
      def arrivals = @arrivals ||= added(everything(@before), everything(@after))

      def guarded_arrivals = @guarded_arrivals ||= added(@before.examples, @after.examples)

      def added(was, now)
        places = was.to_set { |example| [example.path, example.digest] }
        now.reject { |example| places.include?([example.path, example.digest]) }
      end

      # Examples that prove a clause, compared file by file. Proof of a clause
      # that is no longer active is no longer owed.
      def linked
        @before.proofs.select { |reference, _| @project.active?(reference) }.flat_map do |reference, examples|
          now = @after.proofs[reference].group_by(&:path)
          examples.group_by(&:path).flat_map do |path, was|
            pair(was, now.fetch(path, [])).filter_map do |old, new|
              describe(old, new, "“#{Wording.excerpt(old.title)}”, which proves #{reference},")
            end
          end
        end
      end

      # Matches each example with what it became. What is left is matched in order,
      # so that a rewrite of a guarded example reads as a change.
      def pair(was, now)
        pairs = match(was, now)
        remaining = now - pairs.map(&:last)
        pairs.map { |old, new| [old, new || remaining.shift] }
      end

      # The same code first, then the same name, then the same body under a new
      # name. An example with no match is paired with nil.
      def match(was, now)
        remaining = now.dup
        pairs = {}.compare_by_identity
        %i[digest name body].each do |trait|
          was.each do |old|
            next if pairs.key?(old) || old.public_send(trait).nil?

            index = remaining.index { |new| new.public_send(trait) == old.public_send(trait) }
            pairs[old] = remaining.delete_at(index) if index
          end
        end
        was.map { |old| [old, pairs[old]] }
      end

      def describe(old, new, subject)
        return removed(old, subject) if new.nil?
        return notice(new, "proof/skipped", "#{subject} is now skipped") if new.skipped? && !old.skipped?
        # Writing a planned example is what was asked for.
        return if new.digest == old.digest || old.unwritten?

        lost = old.assertions - new.assertions
        return notice(new, "proof/weakened", "#{subject} lost #{Wording.count(lost, 'assertion')}") if lost.positive?

        notice(new, "proof/changed", "#{subject} changed: confirm it can still fail for the same reason")
      end

      def removed(old, subject)
        line = @after.file(old.path) ? old.line : 1
        Finding.new(severity: :notice, path: old.path, line: line, code: "proof/removed",
                    message: "#{subject} is gone from this file#{', or lost its tag' if old.guarded?}")
      end

      def notice(example, code, message)
        Finding.new(severity: :notice, path: example.path, line: example.line, message: message, code: code)
      end
    end
  end
end

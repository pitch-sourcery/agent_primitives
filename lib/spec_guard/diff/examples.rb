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

      def findings = standalone + linked

      private

      # Examples guarded with `guard: true`. One that moved whole to another file,
      # or that now names a clause as well, is still guarded.
      def standalone
        now = @after.examples.group_by(&:path)
        @before.examples.select(&:standalone?).group_by(&:path).flat_map do |path, was|
          candidates = now.fetch(path, []).reject { |example| already_linked?(example) }
          pair(was, candidates).filter_map do |old, new|
            new ||= moved(old)
            describe(old, new, "the guarded example “#{Wording.excerpt(old.title)}”")
          end
        end
      end

      # Proves a clause, and did before, so it is not what a plain guard became.
      def already_linked?(example)
        return false if example.standalone?

        @linked_before ||= @before.examples.reject(&:standalone?).group_by(&:path)
        @linked_before.fetch(example.path, []).any? { |old| old.digest == example.digest || old.name == example.name }
      end

      def moved(old)
        arrivals.find { |example| example.digest == old.digest && example.path != old.path }
      end

      # Guarded examples that were not in their file before.
      def arrivals
        @arrivals ||= begin
          places = @before.examples.to_set { |example| [example.path, example.digest] }
          @after.examples.reject { |example| places.include?([example.path, example.digest]) }
        end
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

      # Matches each example with what it became: the same code first, then the
      # same name, then whatever is left in order, so that a rename reads as a
      # change. An example with no match is paired with nil.
      def pair(was, now)
        remaining = now.dup
        pairs = {}.compare_by_identity
        %i[digest name].each do |trait|
          was.each do |old|
            next if pairs.key?(old)

            index = remaining.index do |new|
              !old.public_send(trait).nil? && new.public_send(trait) == old.public_send(trait)
            end
            pairs[old] = remaining.delete_at(index) if index
          end
        end
        was.map { |old| [old, pairs.fetch(old) { remaining.shift }] }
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
                    message: "#{subject} is gone from this file, or lost its tag")
      end

      def notice(example, code, message)
        Finding.new(severity: :notice, path: example.path, line: example.line, message: message, code: code)
      end
    end
  end
end

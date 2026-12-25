# frozen_string_literal: true

module SpecGuard
  class Diff
    # What a change did to the capability docs.
    class Docs
      # How much each status promises. An unknown status ranks below them all, so
      # a typo that sheds a built doc's obligations reads as a downgrade.
      RANKS = { "deprecated" => 0, "shaping" => 1, "planned" => 2, "built" => 3, "amending" => 3 }.freeze
      UNKNOWN_RANK = -1

      # From here on people rely on the wording of a clause.
      AGREED = %w[planned built amending deprecated].freeze

      def initialize(before, after)
        @before = before
        @after = after
      end

      def findings
        @before.capabilities.flat_map do |was|
          now = @after.capability(was.name)
          next [removed(was)] if now.nil?
          next [unreadable(now)] if now.clauses.empty? && now.findings.any?

          [incomplete(was, now), status(was, now), history(was, now)].compact + clauses(was, now)
        end
      end

      private

      def removed(was)
        notice(was.path, 1, "doc/removed",
               "capability doc deleted, with #{Wording.count(was.active_clauses.size, 'active clause')}: " \
               "to withdraw a capability and keep its record, set `status: deprecated`")
      end

      # Comparing a doc that no longer parses would report every clause as deleted.
      def unreadable(now)
        fault = now.findings.first
        notice(now.path, fault.line, "doc/unreadable",
               "this doc cannot be read, so it was not compared: #{fault.message}")
      end

      # What could not be read then cannot be compared now.
      def incomplete(was, now)
        return if was.findings.empty?

        notice(now.path, 1, "doc/unreadable",
               "this doc could not be read in full at the earlier revision, so it was not compared in full: " \
               "#{was.findings.first.message}")
      end

      def status(was, now)
        if rank(now) < rank(was)
          notice(now.path, 1, "status/downgraded",
                 "status went #{was.status} → #{now.status || '(none)'}, which drops the proof this doc owed")
        elsif was.amending? && now.built?
          notice(now.path, 1, "status/closed-out",
                 "status went amending → built: confirm that every new clause is proven")
        end
      end

      def rank(capability) = RANKS.fetch(capability.status, UNKNOWN_RANK)

      # History only grows, so the old entries must all be there in the same order.
      # A merge can put new ones between them.
      def history(was, now)
        rest = now.history
        entry = was.history.find do |old|
          index = rest.index(old)
          rest = rest.drop(index + 1) if index
          index.nil?
        end
        return if entry.nil?

        notice(now.path, 1, "history/rewritten",
               "history entry #{quote(entry)} was edited, removed or reordered: correct a wrong entry with a new one")
      end

      # A history entry does not excuse new wording: the notice is where a person
      # sees both versions.
      def clauses(was, now)
        agreed = AGREED.include?(was.status)
        was.clauses.flat_map { |old| clause(now, old, now.clause(old.id), agreed: agreed) }
      end

      def clause(now, old, new, agreed:)
        return [vanished(now, old, agreed: agreed)] if new.nil?

        found = [(rewritten(now, old, new) if agreed)]
        if new.active? then found << evaluations(now, old, new)
        elsif old.active? then found << deactivated(now, old, new)
        end
        found << revived(now, old, new) if !old.active? && old.ended != new.ended
        found.compact
      end

      def vanished(now, old, agreed:)
        advice = " Use `spec_guard supersede` or `retire`, which keep the record of it " \
                 "(`superseded_by:` or `retired_on:`)"
        notice(now.path, 1, "intent/vanished", "#{old.id} is gone: #{quote(old.text)}.#{advice if agreed}")
      end

      def deactivated(now, old, new)
        notice(now.path, new.line, "intent/deactivated",
               "#{old.id} is now #{new.ended}: #{quote(old.text)}. Confirm that this was asked for")
      end

      def revived(now, old, new)
        notice(now.path, new.line, "intent/revived",
               "#{old.id} was #{old.ended}, and is now #{new.ended || 'active again'}: #{quote(old.text)}")
      end

      def rewritten(now, old, new)
        was = Wording.one_line(old.text)
        is = Wording.one_line(new.text)
        return if was == is

        notice(now.path, new.line, "intent/rewritten",
               "#{old.id} promises something else under the same id",
               [Finding::Detail.new(label: "was", text: was), Finding::Detail.new(label: "now", text: is),
                Finding::Detail.new(text: "to change a promise, use `spec_guard supersede`")])
      end

      def evaluations(now, old, new)
        dropped = old.evaluations - new.evaluations
        added = new.evaluations - old.evaluations
        return if dropped.empty?

        if added.empty?
          return notice(now.path, new.line, "evaluation/dropped",
                        "#{new.id} no longer names #{dropped.join(', ')}: it is proven by less than it was")
        end

        moved(now, new, dropped, added)
      end

      def moved(now, clause, dropped, added)
        elsewhere = added.reject { |path| dropped.map { |old| layer(old) }.include?(layer(path)) }
        moved = "#{clause.id} moved its proof from #{dropped.join(', ')} to"
        if elsewhere.any?
          notice(now.path, clause.line, "evaluation/relayered",
                 "#{moved} #{elsewhere.join(', ')}, another kind of spec: confirm it can fail for the same reason")
        else
          notice(now.path, clause.line, "evaluation/moved",
                 "#{moved} #{added.join(', ')}: confirm the new file proves what the old one did")
        end
      end

      # spec/system/comments_spec.rb is in the "system" layer.
      def layer(path) = path.delete_prefix("#{@after.config.specs}/").split("/").first

      def quote(text) = "“#{Wording.excerpt(text)}”"

      def notice(path, line, code, message, details = [])
        Finding.new(severity: :notice, path: path, line: line, message: message, code: code, details: details)
      end
    end
  end
end

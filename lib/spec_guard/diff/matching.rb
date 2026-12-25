# frozen_string_literal: true

module SpecGuard
  class Diff
    # Works out what each example became. The results are pairs of an old example
    # and the new one, or nil when it is gone.
    module Matching
      # How to tell, surest first: the same code, then the same name, then the same
      # body under a new name. A one-liner has no name, so it is known by its group.
      TRAITS = [%i[digest place], %i[digest], %i[name place], %i[name], %i[body], %i[nameless_place]].freeze

      module_function

      # The pairs that share a trait.
      def alike(was, now)
        pairs = {}.compare_by_identity
        renamed = renames(was, now)
        TRAITS.each do |traits|
          free = (now - pairs.values).group_by { |new| values(new, traits) }.select { |sought, _| sought.all? }
          (was - pairs.keys).each do |old|
            new = take(free.fetch(values(old, traits), [])) { |other| stayed?(old, other, renamed) }
            pairs[old] = new if new
          end
        end
        was.map { |old| [old, pairs[old]] }
      end

      # The same, with what is left matched in order, so that a full rewrite of an
      # example reads as a change.
      def in_order(was, now)
        pairs = alike(was, now)
        remaining = now - pairs.map(&:last)
        pairs.map { |old, new| [old, new || remaining.shift] }
      end

      # Looks for the missing ones in other files. `arrivals` holds the examples
      # that are new in their file, by digest. Each stands for one.
      def moved(pairs, arrivals)
        pairs.map do |old, new|
          [old, new || take(arrivals.fetch(old.digest, [])) do |other|
            other.path != old.path && same_setting?(old, other)
          end]
        end
      end

      # Many examples share a line such as `it { is_expected.to be_valid }`. The same
      # line in another group is the same example when its setup came along, when the
      # group itself was renamed, or when a group was put around it or taken away.
      def stayed?(old, new, renamed)
        same_setting?(old, new) || [old, new].all? { |example| renamed.include?(example.place) } ||
          old.place.first(new.place.size) == new.place || new.place.first(old.place.size) == old.place
      end

      # The groups that are there on one side only.
      def renames(was, now)
        old, new = [was, now].map { |list| list.to_set(&:place) }
        old ^ new
      end

      def same_setting?(old, new) = old.place == new.place || old.setup_digest == new.setup_digest

      # Takes the first one that will do off the list.
      def take(list, &)
        index = list.index(&)
        list.delete_at(index) if index
      end

      def values(example, traits) = traits.map { |trait| example.public_send(trait) }
    end
  end
end

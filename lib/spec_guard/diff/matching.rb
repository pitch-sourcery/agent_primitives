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
        TRAITS.each do |traits|
          free = (now - pairs.values).group_by { |new| values(new, traits) }
          (was - pairs.keys).each do |old|
            sought = values(old, traits)
            new = free[sought]&.shift if sought.all?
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
          same = new ? [] : arrivals.fetch(old.digest, [])
          index = same.index { |other| other.path != old.path }
          [old, index ? same.delete_at(index) : new]
        end
      end

      def values(example, traits) = traits.map { |trait| example.public_send(trait) }
    end
  end
end

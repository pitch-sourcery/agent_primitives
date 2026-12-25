# frozen_string_literal: true

module SpecGuard
  # What the tags in the suite say about the `evaluations:` of one capability.
  class Evaluations
    def initialize(suite, capability)
      @suite = suite
      @capability = capability
    end

    # The clauses whose list differs from the tags, each with its new list.
    def changes
      @capability.active_clauses.to_h { |clause| [clause, files(clause)] }
                 .reject { |clause, paths| paths == clause.evaluations }
    end

    # The order already in the doc, then new files by name. The tags in a file that
    # is not valid Ruby cannot all be seen, so it keeps its place.
    def files(clause)
      tagged = proofs(clause).map(&:path).uniq.sort
      broken = clause.evaluations.select { |path| @suite.file(path)&.valid? == false }
      (clause.evaluations & (tagged | broken)) | tagged
    end

    # What is missing before the capability is built, one line for each: a proof
    # for every clause, and a body for every planned case.
    def owed
      @capability.active_clauses.flat_map do |clause|
        next ["#{clause.id}  no example is tagged"] if proofs(clause).empty?

        proofs(clause).select { |example| example.unwritten? || example.skipped? }.map do |example|
          "#{clause.id}  #{example.path}:#{example.line} #{example.unwritten? ? 'is not written' : 'is skipped'}"
        end
      end
    end

    def describe(changes)
      changes.map { |clause, paths| "#{@capability.reference(clause)}: #{difference(clause.evaluations, paths)}" }
    end

    private

    def proofs(clause) = @suite.proofs[@capability.reference(clause)]

    def difference(old, new)
      changes = (new - old).map { |path| "+ #{path}" } + (old - new).map { |path| "- #{path}" }
      changes.empty? ? "removed repeated files" : changes.join(", ")
    end
  end
end

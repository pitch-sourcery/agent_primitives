# frozen_string_literal: true

require_relative "spec_guard/version"

# Guards the specs you care about. Reports when a change removes, skips or
# weakens a guarded example, and checks that every promise written in a
# capability doc is proven by one.
module SpecGuard
  class Error < StandardError; end
end

require_relative "spec_guard/wording"
require_relative "spec_guard/finding"
require_relative "spec_guard/reference"
require_relative "spec_guard/config"
require_relative "spec_guard/capability"
require_relative "spec_guard/suite"
require_relative "spec_guard/project"
require_relative "spec_guard/baseline"
require_relative "spec_guard/check"
require_relative "spec_guard/diff"
require_relative "spec_guard/proofs"
require_relative "spec_guard/example_tagger"
require_relative "spec_guard/example_planner"
require_relative "spec_guard/evaluations"
require_relative "spec_guard/status_change"
require_relative "spec_guard/agreement"
require_relative "spec_guard/capability_editor"

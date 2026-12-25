# frozen_string_literal: true

require_relative "lib/spec_guard/version"

Gem::Specification.new do |spec|
  spec.name = "spec_guard"
  spec.version = SpecGuard::VERSION
  spec.authors = ["Chris Bellairs"]
  spec.email = ["chris@pitchd.ai"]

  spec.summary = "Know when a change removes or weakens your RSpec examples."
  spec.description = "Compares your specs with an earlier revision and reports the examples that were removed, " \
                     "skipped or lost assertions. Tag the ones that matter most to hear about any change, or keep a " \
                     "written spec of your whole app with every promise proven by an example."
  spec.homepage = "https://github.com/pitch-sourcery/spec_guard"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "exe/*", "examples/**/*.{md,json}", "LICENSE", "README.md", "CHANGELOG.md",
                   base: __dir__]
  spec.bindir = "exe"
  spec.executables = ["spec_guard"]

  spec.add_dependency "prism", ">= 0.19", "< 3"
end

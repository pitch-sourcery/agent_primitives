# frozen_string_literal: true

require "spec_helper"

RSpec.describe "The packaged gem" do # rubocop:disable RSpec/DescribeClass
  let(:root) { File.expand_path("..", __dir__) }
  let(:gemspec) { Gem::Specification.load(File.join(root, "spec_guard.gemspec")) }

  it "ships the library, the executable and the examples, and no specs" do
    expect(gemspec.files).to include(*Dir.glob("lib/**/*.rb", base: root), "exe/spec_guard", "README.md", "LICENSE")
    expect(gemspec.files.grep(%r{\Aexamples/skills/.+/SKILL\.md\z})).not_to be_empty
    expect(gemspec.files.grep(%r{\A(?:spec|fixtures)/})).to be_empty
  end

  it "has an executable that runs" do
    expect(File).to be_executable(File.join(root, "exe/spec_guard"))

    output, status = Open3.capture2e(RbConfig.ruby, "-Ilib", "exe/spec_guard", "check", "--path", "fixtures/app",
                                     chdir: root)
    expect(status).to be_success, output
  end
end

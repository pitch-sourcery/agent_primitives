# frozen_string_literal: true

require "spec_helper"

# Whether an example that left its place is still there.
RSpec.describe SpecGuard::Diff::Matching do
  let(:line) { "it { is_expected.to be_valid }" }
  let(:user) { "RSpec.describe 'User' do\n  subject { build(:user) }\n  #{line}\nend\n" }

  def reports(before, after)
    init_repository
    [before, after].each_with_index do |files, index|
      git "rm", "-rfq", "--ignore-unmatch", "." if index == 1
      files.each { |name, body| write "spec/#{name}_spec.rb", body }
      write "app.rb", ""
      commit if index.zero?
    end
    SpecGuard::Diff.new(project, all: true).call.findings.map { |finding| [finding.code, finding.path] }
  end

  it "reports an example that is gone, when another group gets the same line" do
    team = user.gsub("User", "Team").sub(":user", ":team")

    expect(reports({ "user" => user }, { "team" => team })).to eq([["proof/removed", "spec/user_spec.rb"]])
  end

  it "reports the same within one file, when the group is still there" do
    body = <<~RUBY
      RSpec.describe User do
        context("admin") { subject { build(:admin) }; #{line}; it("is an admin") { expect(subject).to be_admin } }
        context("guest") { subject { build(:guest) }; it("is a guest") { expect(subject).to be_guest } }
      end
    RUBY
    after = body.sub("#{line}; ", "").sub('it("is a guest")', "#{line}; it(\"is a guest\")")

    expect(reports({ "user" => body }, { "user" => after })).to eq([["proof/removed", "spec/user_spec.rb"]])
  end

  it "says nothing when an example moves with its setup, or its group gets a new name" do
    expect(reports({ "user" => user }, { "account" => user.sub("User", "Accounts") })).to be_empty
  end

  it "says nothing when a group gets a new name and another setup" do
    after = user.sub("User", "A user").sub("build(:user)", "create(:user)")

    expect(reports({ "user" => user }, { "user" => after })).to be_empty
  end

  it "says nothing when a group with a setup is put around an example" do
    after = user.sub(line, "context('new') { before { save }; let(:x) { 1 }; #{line} }")

    expect(reports({ "user" => user }, { "user" => after })).to be_empty
    expect(reports({ "user" => after }, { "user" => user })).to be_empty
  end
end

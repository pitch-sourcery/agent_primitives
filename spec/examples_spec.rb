# frozen_string_literal: true

require "spec_helper"
require "shellwords"

# A skill with broken frontmatter never loads, and nothing says so.
RSpec.describe "The example skills" do # rubocop:disable RSpec/DescribeClass
  let(:examples) { File.expand_path("../examples", __dir__) }

  %w[skills/capabilities/SKILL.md skills/capturing-capabilities/SKILL.md].each do |path|
    describe path do
      let(:body) { File.read(File.join(examples, path), encoding: "UTF-8") }

      it "is named for its folder and says when to use it" do
        frontmatter = YAML.safe_load(body[/\A---\n(.*?)\n---\n/m, 1])

        expect(frontmatter["name"]).to eq(File.basename(File.dirname(path)))
        expect(frontmatter["description"]).to include("Use ")
        expect(frontmatter["description"].length).to be <= 1024
      end

      it "names only commands that exist" do
        commands = body.scan(/`?spec_guard ([a-z]+)/).flatten.uniq

        expect(commands).not_to be_empty
        expect(commands - SpecGuard::CLI::COMMANDS.keys).to be_empty
      end
    end
  end

  it "documents every status and every notice" do
    body = File.read(File.join(examples, "skills/capabilities/SKILL.md"), encoding: "UTF-8")
    codes = Dir.glob("../lib/spec_guard/diff/*.rb", base: examples).flat_map do |file|
      File.read(File.join(examples, file), encoding: "UTF-8").scan(%r{"([a-z]+/[a-z-]+)"}).flatten
    end

    expect(body[/^## Status\n(.*?)^## /m, 1].scan(/^\| `(\w+)`/).flatten)
      .to match_array(SpecGuard::Capability::STATUSES)
    expect(codes.uniq.reject { |code| body.include?("`#{code}`") }).to be_empty
  end

  it "ships settings that Claude Code can read" do
    settings = JSON.parse(File.read(File.join(examples, "claude_code/settings.json")))

    expect(settings.dig("permissions", "deny")).to eq(["Edit(/#{SpecGuard::Config::DEFAULTS[:docs]}/**)"])
  end
end

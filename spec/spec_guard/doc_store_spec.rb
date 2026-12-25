# frozen_string_literal: true

require "spec_helper"

# Docs that people wrote by hand, in shapes that the commands never write.
RSpec.describe SpecGuard::DocStore do
  let(:path) { "docs/capabilities/orders.md" }

  def run(*) = spec_guard(*).then { |status, out, err| [status, out + err] }

  def doc(intent, status: "shaping")
    write path, "---\nstatus: #{status}\nintent:\n#{intent}---\n# Orders\n"
  end

  it "rewords a clause whose `clause:` comes before its `id:`" do
    doc "  - id: I1\n    clause: One.\n  - clause: Two.\n    id: I2\n"

    expect(run("reword", "orders#I2", "Three.").first).to eq(0)
    expect(project.capability("orders").clauses.map { |clause| [clause.id, clause.text] })
      .to eq([["I1", "One."], ["I2", "Three."]])
  end

  it "follows the indentation that is there" do
    doc "    -   id: I1\n        clause: One.\n"

    expect(run("supersede", "orders#I1", "Two.").first).to eq(0)
    expect(read(path)).to include("        superseded_by:\n          - I2\n").and include("    -   id: I2\n")
  end

  # YAML counts these as line breaks, and Ruby does not.
  ["\u2028", "\u0085", "\r"].each do |character|
    it "refuses an edit that #{character.inspect} would put on another clause" do
      doc "  - id: I1\n    clause: \"One#{character} more.\"\n  - id: I2\n    clause: Two.\n"
      before = read(path)

      expect(run("retire", "orders#I1")).to match([2, /was not changed.*it would change another clause/])
      expect(read(path)).to eq(before)
    end
  end

  it "keeps each line's own ending, and gives a new line that of the first" do
    write path, "---\nintent:\n  - id: I1\n    clause: One.\n---\n# Orders\r\n\n## History\n"
    run "history", "orders", "Talked."

    expect(File.binread(File.join(app, path))).to include("# Orders\r\n\n## History\n\n- ").and end_with("Talked.\n")
  end

  it "keeps the comments between the files of a clause" do
    list = "    evaluations:\n      # the main one\n      - spec/a_spec.rb\n"
    doc "  - id: I1\n    clause: One.\n#{list}      - spec/b_spec.rb\n"
    write "spec/a_spec.rb", 'it("a", guard: "orders#I1") { expect(1).to eq(1) }'
    write "spec/c_spec.rb", 'it("a", guard: "orders#I1") { expect(1).to eq(1) }'
    run "sync"

    expect(read(path)).to include("#{list}      - spec/c_spec.rb\n---")
  end

  it "writes emoji as they are" do
    doc "  - id: I1\n    clause: One.\n"
    run "add", "orders", "A buyer sees 🎉: always. C:\\U0001F600"

    expect(read(path)).to include("🎉")
    expect(project.capability("orders").clause("I2").text).to eq("A buyer sees 🎉: always. C:\\U0001F600")
  end

  it "leaves no spec file behind when the doc cannot be edited" do
    doc "  - {id: I1, clause: One.}\n"

    expect(run("plan", "orders#I1", "spec/new_spec.rb", "works").first).to eq(2)
    expect(File).not_to exist(File.join(app, "spec/new_spec.rb"))
  end

  it "reports a doc that is not valid UTF-8, and still reads the others" do
    doc "  - id: I1\n    clause: One.\n", status: "planned"
    File.binwrite(File.join(app, "docs/capabilities/broken.md"), "---\nintent:\n---\ncaf\xE9\n")

    expect(run("check")).to match([1, /broken\.md\n.*not valid UTF-8.*2 capabilities, 1 clause/m])
    expect(run("sync")).to match([0, /broken\.md:1 was left alone: not valid UTF-8/])
    expect(run("history", "orders", "Talked.").first).to eq(0)
  end

  it "reads a doc with a byte order mark, and skips what is not a doc" do
    write path, "\uFEFF---\nstatus: planned\nintent:\n  - id: I1\n    clause: One.\n---\n"
    write "docs/capabilities/README.md", "# How we write these\n"
    FileUtils.mkdir_p(File.join(app, "docs/capabilities/folder.md"))

    expect(run("check")).to eq([0, "1 capability, 1 clause — no offences\n"])
  end
end

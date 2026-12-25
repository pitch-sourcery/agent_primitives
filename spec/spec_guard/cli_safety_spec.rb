# frozen_string_literal: true

require "spec_helper"

# Ways in which a promise on the main branch could be lost with every check green.
RSpec.describe SpecGuard::CLI do
  let(:path) { "docs/capabilities/orders.md" }
  let(:spec) { "spec/order_spec.rb" }

  def run(*) = spec_guard(*).then { |status, out, err| [status, out + err] }

  def run!(*) = run(*).then { |status, output| status.zero? ? output : raise(output) }

  def change(file, from, to) = write(file, read(file).sub(from, to))

  before do
    init_repository
    git "checkout", "-q", "-b", "main"
    write spec, <<~RUBY
      RSpec.describe "Orders" do
        it("refuses", guard: "orders#I1") { expect(1).to eq(1) }
        it("cancels", guard: "orders#I2") { expect(2).to eq(2) }
      end
    RUBY
    run! "add", "orders", "An order never exceeds its limit."
    run! "add", "orders", "A buyer can cancel."
    run! "sync"
    commit
  end

  it "reports a clause left with two sentences by a merge" do
    change path, "clause: A buyer can cancel.", "clause: A buyer can cancel.\n    clause: Another promise."

    expect(run("check")).to match([1, %r{`clause:` is there twice in one place.*doc/malformed}])
    expect(run("reword", "orders#I2", "Third.").first).to eq(2)
  end

  it "never writes over a file that is not a capability doc" do
    write "docs/capabilities/README.md", "Kept."

    expect(run("add", "README", "One.")).to match([2, /README.md describes the folder/])
    expect(run("add", "Orders", "One.")).to match([2, /differs from orders only in case/])
    expect(read("docs/capabilities/README.md")).to eq("Kept.")
  end

  it "says which project a new doc belongs to when run inside one" do
    err = StringIO.new
    status = described_class.new(["add", "invoices", "One.", "--path", File.join(app, "docs")], err: err).run

    expect([status, err.string]).to match([2, /inside the project at #{Regexp.escape(app)}:/])
  end

  it "gives each clause its own id when commands run at once" do
    command = [RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__),
               File.expand_path("../../exe/spec_guard", __dir__)]
    Array.new(5) { |number| spawn(*command, "add", "orders", "Promise #{number}.", "--path", app, out: File::NULL) }
         .each { |pid| Process.wait(pid) }

    expect(project.capability("orders").clauses.map(&:id)).to eq(%w[I1 I2 I3 I4 I5 I6 I7])
    expect(Dir.glob("**/*.tmp", base: app)).to be_empty
  end

  it "looks in the project's own folder when git runs it as a hook" do
    change path, "never exceeds", "may exceed"
    environment = { "GIT_DIR" => File.join(app, ".git"), "GIT_WORK_TREE" => Dir.tmpdir }
    before = ENV.to_h.slice(*environment.keys)
    ENV.update(environment)

    expect(run!("diff")).to include("intent/rewritten")
  ensure
    environment.each_key { |name| ENV[name] = before[name] }
  end

  it "says when the doc could not be read at the earlier revision" do
    change path, "status: built", "status: built: x"
    commit
    change path, "status: built: x", "status: built"
    change path, "never exceeds", "may exceed"

    expect(run!("diff")).to include("could not be read in full at the earlier revision")
    expect(run("reword", "orders#I1", "Weaker.")).to match([2, /already agreed/])
  end

  it "keeps covering the whole suite when a change turns `all` off" do
    write ".spec_guard.yml", "all: true\n"
    write "spec/other_spec.rb", 'it("works") { expect(1).to eq(1) }'
    commit
    write ".spec_guard.yml", "all: false\n"
    write "spec/other_spec.rb", ""

    expect(run!("diff")).to include("proof/removed")
    expect(run!("diff", "--no-all")).to include("no guarded spec got weaker")
  end

  it "asks for no specs of a deprecated capability" do
    run! "status", "orders", "deprecated"
    write spec, ""

    expect(run!("check")).to include("no offences")
  end

  it "keeps a merged clause from being reworded after the docs move" do
    FileUtils.mv(File.join(app, "docs/capabilities"), File.join(app, "docs/promises"))
    write ".spec_guard.yml", "docs: docs/promises\n"

    expect(run("reword", "orders#I1", "Weaker.")).to match([2, /already agreed/])
  end

  it "keeps a clause from being reworded after a squash merge" do
    git "checkout", "-q", "-b", "first"
    run! "add", "orders", "A third promise."
    commit
    git "checkout", "-q", "-b", "second"
    git "checkout", "-q", "main"
    git "merge", "-q", "--squash", "first"
    commit
    git "checkout", "-q", "second"
    run! "add", "orders", "A fourth promise."

    expect(run("reword", "orders#I3", "Weaker.")).to match([2, /already agreed/])
    expect(run("reword", "orders#I4", "A better fourth promise.").first).to eq(0)
  end

  it "lets a clause be reworded when another one took its id on the main branch" do
    git "checkout", "-q", "-b", "mine"
    run! "add", "orders", "My promise."
    commit
    git "checkout", "-q", "main"
    run! "add", "orders", "Their promise."
    commit
    git "checkout", "-q", "mine"

    expect(run("reword", "orders#I3", "My better promise.").first).to eq(0)
  end

  it "looks at every main branch, as one can be out of date" do
    run! "add", "orders", "A third promise."
    commit
    git "update-ref", "refs/remotes/origin/main", "main"
    git "update-ref", "refs/remotes/origin/master", "main~1"
    git "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/master"
    git "checkout", "-q", "-b", "work"

    expect(run("reword", "orders#I3", "Weaker.")).to match([2, /already agreed/])
  end

  it "counts the main branch of the repository that a fork came from" do
    git "update-ref", "refs/remotes/origin/main", "main"
    git "checkout", "-q", "-b", "work"
    run! "add", "orders", "A third promise."
    commit
    git "update-ref", "refs/remotes/upstream/main", "work"

    expect(run("reword", "orders#I3", "Weaker.")).to match([2, /already agreed/])
  end

  it "leaves out an old main branch with another history, and one that is only left over" do
    git "branch", "master"
    run! "add", "orders", "A third promise."
    commit
    expect(run("reword", "orders#I3", "Weaker.")).to match([2, /already agreed/])

    git "branch", "-D", "master"
    git "update-ref", "refs/remotes/origin/master", git("commit-tree", "-m", "old", "main^{tree}").strip
    git "checkout", "-q", "-b", "work"
    expect(run("reword", "orders#I3", "Weaker.")).to match([2, /already agreed/])
  end

  it "reports a clause that is made active again by hand" do
    run! "retire", "orders#I2"
    commit
    change path, /    retired_on: .*\n/, ""

    expect(run!("diff")).to include("I2 was retired").and include("is now active again")
  end

  it "writes unusual spaces and line breaks in a clause as plain spaces" do
    run! "add", "orders", "One\u2028two\u0085three\u00a0four."

    expect(project.capability("orders").clauses.last.text).to eq("One two three four.")
    expect(run("reword", "orders#I3", "Three.").first).to eq(0)
  end

  it "lets the only planned case of a draft go" do
    run! "add", "drafts", "One.", "--status", "shaping"
    run! "plan", "drafts#I1", "spec/draft_spec.rb", "does one"
    delete "spec/draft_spec.rb"

    expect(run!("sync")).to include("drafts#I1: - spec/draft_spec.rb")
    expect(run!("check")).to include("no offences")
  end

  it "lets a clause be reworded before the first commit" do
    FileUtils.rm_rf(File.join(app, ".git"))
    init_repository

    expect(run("reword", "orders#I1", "Better.").first).to eq(0)
  end

  it "asks for the full history when there is no commit in common" do
    git "checkout", "-q", "--orphan", "apart"
    commit "apart"

    expect(run("diff", "--base", "main")).to match([2, /have no commit in common: fetch the full history/])
  end

  it "reports a clause of a deprecated capability that was reworded by hand" do
    run! "status", "orders", "deprecated"
    commit
    change path, "A buyer can cancel.", "A buyer can sometimes cancel."

    expect(run!("diff")).to include("intent/rewritten")
  end

  it "keeps a proof whose file is not valid Ruby for now" do
    change spec, /\bend\b/, ""

    expect(run!("sync")).to include("matches the tags")
    expect(read(path)).to include("- #{spec}")
  end

  it "goes on to the next doc after one that it cannot edit" do
    write "docs/capabilities/a.md", <<~MARKDOWN
      ---
      { capability: a, name: A, status: built, intent: [{ id: I1, clause: One., evaluations: [spec/a_spec.rb] }] }
      ---
    MARKDOWN
    write "spec/b_spec.rb", 'RSpec.describe("B") { it("b", guard: "orders#I2") { expect(1).to eq(1) } }'
    write "spec/c_spec.rb", 'RSpec.describe("C") { it("c", guard: "a#I1") { expect(1).to eq(1) } }'

    expect(run!("sync")).to include("docs/capabilities/a.md was left alone")
    expect(read(path)).to include("- spec/b_spec.rb")
  end

  it "lists a planned case to delete, not to tag, when its clause goes" do
    run! "status", "orders", "amending"
    run! "supersede", "orders#I1", "A stricter limit."
    run! "plan", "orders#I3", spec, "refuses more"
    output = run!("remove", "orders#I3")

    expect(output).to include("Delete each case that was planned for it:").and include("refuses more")
    expect(output).not_to include("spec_guard tag")
  end

  it "names the file that is nested too deeply to read" do
    write "spec/deep_spec.rb", "# guard\nx#{'.a' * 20_000}\n"

    expect(run("check")).to match([2, %r{spec/deep_spec.rb is nested too deeply}])
  end

  it "says so when it cannot tell what is merged" do
    git "branch", "-m", "develop"

    expect(run("reword", "orders#I1", "Weaker.")).to match([2, /is committed, and no main branch was found/])
  end

  it "hands the proof back to a clause that becomes active again" do
    run! "supersede", "orders#I1", "An order never exceeds its new limit."
    expect(run!("tag", "#{spec}:2", "orders#I3")).to include("orders#I3")
    output = run!("remove", "orders#I3")
    expect(output).to include("spec_guard tag #{spec}:2 'orders#I1'")

    run! "tag", "#{spec}:2", "orders#I1"
    run! "sync"
    expect(run!("check")).to include("no offences")
  end

  it "keeps a clause whose first key is taken out" do
    change path, /  - id: I2.*?(?=---)/m, "  - evaluations:\n      - #{spec}\n    id: I2\n    clause: Two.\n"
    run! "retire", "orders#I2"

    expect(read(path)).to include("  - id: I2\n    clause: Two.\n    retired_on:")
  end

  it "shows the whole of a long clause that was rewritten" do
    run! "add", "orders", "#{'A long promise ' * 10}to 100 pounds."
    commit
    change path, "100 pounds", "900 pounds"

    expect(run!("diff")).to include("to 100 pounds.", "to 900 pounds.")
  end

  it "records a reason, even one that the history mentions" do
    run! "status", "orders", "built", "--why", "Finance asked."
    run! "status", "orders", "built", "--why", "Finance"

    expect(project.capability("orders").history.last).to end_with("built. Finance")
  end

  it "takes a plan by its full path" do
    write "docs/plans/a.md", "A plan."
    run! "status", "orders", "amending", "--plan", File.join(app, "docs/plans/a.md")

    expect(read(path)).to include("plan: docs/plans/a.md")
  end

  it "reports a clause that replaces itself, and one retired on no date" do
    change path, "- id: I1", "- id: I1\n    superseded_by: [I1]"
    change path, "- id: I2", "- id: I2\n    retired_on: false"

    expect(run("check")).to match([1, /`retired_on:` of I2 must be a date/])
    change path, "\n    retired_on: false", ""
    expect(run("check")).to match([1, %r{I1 is superseded by I1.*clause/dangling-supersession}])
  end
end

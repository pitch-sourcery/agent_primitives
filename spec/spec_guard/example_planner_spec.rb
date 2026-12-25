# frozen_string_literal: true

require "spec_helper"

# A capability doc as the intent to build: its clauses and the cases that will
# prove them are agreed before any code exists.
RSpec.describe SpecGuard::ExamplePlanner do
  let(:spec) { "spec/policies/comment_policy_spec.rb" }

  def run(*) = spec_guard(*).then { |status, out, err| [status, out + err] }

  def run!(*)
    status, output = run(*)
    raise output unless status.zero?

    output
  end

  def comment = project.capability("comments")

  def draft
    run! "add", "comments", "Only the author can delete a comment.", "--status", "shaping"
    run! "plan", "comments#I1", spec, "permits the author"
  end

  it "takes a capability from intent to built" do
    draft
    run! "plan", "comments#I1", spec, "denies another member"
    run! "status", "comments", "planned"

    expect(comment.clause("I1").evaluations).to eq([spec])
    expect(run!("check")).to include("no offences").and include("still to write: 2 planned examples")
    expect(run!("proofs",
                "comments#I1")).to match(/:4  permits the author\s+to write\n\s+:5  denies another member\s+to write/)
    expect(run("status", "comments", "built")).to match([2, /I1  #{spec}:4 is not written\n  I1  #{spec}:5 is not/])

    write spec, read(spec).gsub(/, guard: .*$/) { |tag| "#{tag} do\n    expect(policy).to be_ok\n  end" }
    run! "status", "comments", "built"
    expect(run!("check")).to eq("1 capability, 1 clause — no offences\n")
  end

  it "starts a new spec file with the helper the app has" do
    write "spec/rails_helper.rb", ""
    draft

    expect(read(spec)).to eq(<<~SPEC)
      # frozen_string_literal: true

      require "rails_helper"

      RSpec.describe "Comment policy" do
        it "permits the author", guard: "comments#I1"
      end
    SPEC
  end

  it "adds to the end of the first group of a file that is there" do
    write spec, <<~SPEC
      RSpec.describe CommentPolicy do
        context "when signed in" do
          it("reads") { expect(1).to eq(1) }
        end
      end
    SPEC
    draft
    run! "plan", "comments#I1", spec, 'denies "guests" #{here}' # rubocop:disable Lint/InterpolationCheck

    expect(read(spec)).to end_with(<<~SPEC)
        end

        it "permits the author", guard: "comments#I1"
        it "denies \\"guests\\" \\\#{here}", guard: "comments#I1"
      end
    SPEC
  end

  it "passes over groups that are shared or skipped" do
    skipped = "RSpec.shared_examples \"a\" do\n  describe \"b\" do\n  end\nend\nRSpec.xdescribe \"c\" do\nend\n"
    write spec, "#{skipped}describe \"d\" do\nend\n"
    draft

    expect(read(spec)).to eq("#{skipped}describe \"d\" do\n  it \"permits the author\", guard: \"comments#I1\"\nend\n")
  end

  it "keeps a file's encoding, and refuses a name that it cannot hold" do
    FileUtils.mkdir_p(File.join(app, File.dirname(spec)))
    File.binwrite(File.join(app, spec), "# encoding: iso-8859-1\r\nRSpec.describe \"caf\xE9\" do\r\nend\r\n")
    draft

    expect(File.binread(File.join(app, spec))).to end_with("caf\xE9\" do\r\n  it \"permits the author\", ".b +
                                                           "guard: \"comments#I1\"\r\nend\r\n".b)
    expect(run("plan", "comments#I1", spec, "é")).to match([2, /was not changed/])
  end

  it "refuses a place it cannot write to, and changes nothing" do
    draft
    write "spec/one_line_spec.rb", 'RSpec.describe("a") { it("b") { expect(1).to eq(1) } }'

    expect { expect(run("plan", "comments#I1", spec, "permits the author")).to match([2, /:4 already has/]) }
      .not_to(change { read(spec) })
    expect(run("plan", "comments#I1", "spec/one_line_spec.rb", "x")).to match([2, /by hand/])
    expect(run("plan", "comments#I1", "app/comment.rb", "x")).to match([2, /not a spec file/])
    expect(run("plan", "comments#I1", "../spec/x_spec.rb", "x")).to match([2, /not a spec file/])
    expect(comment.clause("I1").evaluations).to eq([spec])
  end

  it "refuses to plan on a built doc" do
    run! "add", "comments", "Only the author can delete a comment."

    expect(run("plan", "comments#I1", spec, "permits the author")).to match([2, /comments is built: run/])
    expect(File).not_to exist(File.join(app, spec))
  end

  describe "a clause that is not merged yet" do
    before do
      init_repository
      git "checkout", "-q", "-b", "main"
      run! "add", "comments", "Anyone can delete a comment."
      write spec, "RSpec.describe 1 do\n  it(\"deletes\", guard: \"comments#I1\") { expect(1).to eq(1) }\nend\n"
      run! "sync"
      commit
      git "checkout", "-q", "-b", "work"
      run! "status", "comments", "amending"
      run! "supersede", "comments#I1", "Only the author can delete a comment."
      commit
    end

    it "can be reworded, and one that is merged cannot" do
      run! "reword", "comments#I2", "Only its author can delete a comment.", "--why", "Clearer."
      expect(comment.clause("I2").text).to eq("Only its author can delete a comment.")
      expect(comment.history.last).to end_with("reworded: I2. Clearer.")

      run! "add", "comments", "A reader can reply."
      git "checkout", "-q", "-B", "main"
      commit
      expect(run("reword", "comments#I3",
                 "Anyone can reply.")).to match([2, /already agreed: use `spec_guard supersede`/])
      expect(run("remove", "comments#I3")).to match([2, /already agreed: use `spec_guard retire`/])
    end

    it "can be removed, which brings back the clause it replaced" do
      expect(run!("remove", "comments#I2", "--why", "The plan was dropped.")).to include("comments#I1 is active again")
      expect(comment.clause("I1")).to have_attributes(active?: true, evaluations: [spec])
      expect(comment.clause("I2")).to be_nil
      expect(comment.history.last)
        .to end_with("dropped: I2 “Only the author can delete a comment.”. The plan was dropped.")

      run! "status", "comments", "built"
      expect(run!("check")).to include("no offences")
      expect(run!("diff", "--base", "main")).to include("no guarded spec got weaker")
    end

    it "never gives its id to another clause" do
      run! "remove", "comments#I2"
      run! "add", "comments", "A reader can reply."

      expect(comment.clauses.map(&:id)).to eq(%w[I1 I3])
    end
  end

  it "keeps the last clause of a doc" do
    draft

    expect(run("remove", "comments#I1")).to match([2, %r{delete docs/capabilities/comments.md instead}])
  end

  it "treats the main branch as unknown outside a repository" do
    run! "add", "comments", "Only the author can delete a comment."

    expect(run("reword", "comments#I1", "Anyone can.")).to match([2, /may be agreed, as there is no git repository/])
  end

  describe "a planned case in `diff`" do
    before do
      init_repository
      draft
      commit
    end

    it "is silent when the case is written" do
      write spec, read(spec).sub(/$(?=\nend)/, " do\n    expect(1).to eq(1)\n  end")

      expect(run!("diff")).to include("no guarded spec got weaker")
    end

    it "notices when the case is taken out" do
      write spec, read(spec).sub(/^  it .*\n/, "")

      expect(run!("diff")).to include("“permits the author”, which proves comments#I1, is gone")
    end
  end
end

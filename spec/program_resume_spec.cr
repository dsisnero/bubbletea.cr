require "spec"
require "../src/bubbletea"

private RESUME_TOKEN = "test-token-0123456789abcdef"

# Port of Go's resumeReports: returns the keys of each Program Resume report in
# +output+, between the time and the mac, after checking it is signed for this
# process.
private def resume_reports(output : String) : Array(String)
  reports = [] of String
  parts = output.split("\e]7577;")
  parts[1..].each do |sequence|
    sequence = sequence.split('\a').first
    body, _, mac = sequence.partition(":mac=")
    mac.should eq(Digest::SHA256.hexdigest("#{body}:#{RESUME_TOKEN}"))

    prefix = "pid=#{Process.pid.to_i32}:time="
    body.starts_with?(prefix).should be_true
    _time, _, keys = body[prefix.size..].partition(':')
    reports << keys
  end
  reports
end

# Port of Go's resumeKeys: the keys of the report for +pr+.
private def resume_keys(pr : Tea::ProgramResume) : String
  resume_reports(Ansi.set_program_resume(RESUME_TOKEN, Process.pid.to_i32, Time.utc, pr))[0]
end

private def resume_env(with_token : Bool = true) : Ultraviolet::Environ
  vars = ["TERM=xterm-256color"]
  vars << "#{Ansi::ProgramResumeTokenEnv}=#{RESUME_TOKEN}" if with_token
  Ultraviolet::Environ.new(vars)
end

struct ResumeExecFinishedMsg
  include Tea::Msg
  getter error : Exception?

  def initialize(@error : Exception?)
  end
end

# Runs a command from Init and quits when it finishes (Go's execResumeModel).
class ResumeExecModel
  include Tea::Model

  def initialize(@cmd : Tea::OSExecCommand, @resume : Tea::ProgramResume?)
  end

  def init : Tea::Cmd?
    Tea.exec(@cmd, ->(err : Exception?) : Tea::Msg? { ResumeExecFinishedMsg.new(err) })
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    return {self, Tea.quit} if msg.is_a?(ResumeExecFinishedMsg)

    {self, nil}
  end

  def view : Tea::View
    view = Tea::View.new("hello")
    view.program_resume = @resume
    view
  end
end

describe "program resume protocol" do
  # Port of Go test TestCursedRenderer_programResume (upstream bb45cb6, v2.2.0):
  # the renderer reports the command, does not re-report it unchanged, reports a
  # model that reuses its array, clears what it cannot report or what was
  # removed, keeps the record across close, and reports it again on resume.
  it "reports, re-reports and clears the resume command" do
    output = IO::Memory.new
    renderer = Tea::CursedRenderer.new(output, resume_env, 80, 24)
    renderer.start

    step = ->(pr : Tea::ProgramResume?) do
      output.clear
      view = Tea::View.new("hello")
      view.program_resume = pr
      renderer.render(view)
      renderer.flush(false)
      resume_reports(output.to_s)
    end

    nvim = Tea::ProgramResume.new(args: ["nvim", "-S", "/state/1.vim"], dir: "/src")
    step.call(nvim).should eq([resume_keys(nvim)])
    renderer.reports_program_resume?.should be_true

    same = Tea::ProgramResume.new(args: nvim.args.dup, dir: nvim.dir)
    step.call(same).should be_empty

    # A model that reuses its array still gets the change reported.
    args = ["app", "1"]
    step.call(Tea::ProgramResume.new(args: args))
    args[1] = "2"
    step.call(Tea::ProgramResume.new(args: args)).should eq(
      [resume_keys(Tea::ProgramResume.new(args: ["app", "2"]))],
    )

    # A command that can't be reported clears the record.
    step.call(Tea::ProgramResume.new(args: ["./app"])).should eq(["clear=1"])

    step.call(nvim)
    step.call(nil).should eq(["clear=1"])
    renderer.reports_program_resume?.should be_false

    # Closing the renderer, as on exit, suspend, or exec, keeps the record.
    step.call(nvim)
    output.clear
    renderer.close.should be_nil
    resume_reports(output.to_s).should be_empty

    # Getting the terminal back reports again.
    output.clear
    renderer.start
    renderer.flush(false)
    resume_reports(output.to_s).should eq([resume_keys(nvim)])
  end

  # Port of Go test TestCursedRenderer_programResumeWithoutToken: nothing is
  # reported when the terminal didn't give us a token.
  it "reports nothing without a token" do
    output = IO::Memory.new
    renderer = Tea::CursedRenderer.new(output, resume_env(with_token: false), 80, 24)
    renderer.start

    view = Tea::View.new("hello")
    view.program_resume = Tea::ProgramResume.new(args: ["nvim"])
    renderer.render(view)
    renderer.flush(false)

    output.to_s.includes?("7577").should be_false
    renderer.reports_program_resume?.should be_false
  end

  # Port of Go test TestExecProcessProgramResumeToken: a program that resumes
  # itself brings back what it started, so the child must not be resumed in its
  # place.
  it "strips the token from ExecProcess children only while reporting" do
    token_var = "#{Ansi::ProgramResumeTokenEnv}=#{RESUME_TOKEN}"

    cases = [
      {"reporting", Tea::ProgramResume.new(args: ["app"]), false},
      {"not reporting", nil, true},
    ] of Tuple(String, Tea::ProgramResume?, Bool)

    cases.each do |name, resume, want_token|
      cmd = Tea::OSExecCommand.new("sh", ["-c", "true"])
      cmd.env = ENV.to_h.merge({Ansi::ProgramResumeTokenEnv => RESUME_TOKEN})

      program = Tea.new_program(
        ResumeExecModel.new(cmd, resume),
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(IO::Memory.new),
        Tea.with_environment(Ultraviolet::Environ.new([token_var])),
        Tea.without_signals,
      )

      _, err = program.run
      err.should be_nil, name
      cmd.env.not_nil!.has_key?(Ansi::ProgramResumeTokenEnv).should eq(want_token), name
    end
  end
end

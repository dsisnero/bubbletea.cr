require "spec"
require "../src/bubbletea"

# Captures the initial WindowSizeMsg and quits.
class WindowSizeProbeModel
  include Tea::Model

  getter size : Tuple(Int32, Int32)? = nil

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    if msg.is_a?(Tea::WindowSizeMsg)
      @size = {msg.width, msg.height}
      return {self, Tea.quit}
    end

    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("")
  end
end

# ReadyModel signals from Init that the program has reached its event loop.
# Port of Go's readyModel (tty_linux_test.go).
class ReadyModel
  include Tea::Model

  getter ready : Channel(Nil)

  def initialize(@ready : Channel(Nil) = Channel(Nil).new(1))
  end

  def init : Tea::Cmd?
    ready = @ready
    -> : Tea::Msg? do
      ready.send(nil) rescue nil
      nil
    end
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("")
  end
end

# Counts this process's open descriptors. Linux exposes them through
# /proc/self/fd, BSD and macOS through /dev/fd.
private def count_open_fds : Int32?
  %w(/proc/self/fd /dev/fd).each do |path|
    return Dir.children(path).size if Dir.exists?(path)
  end
  nil
end

private def with_columns_lines(columns : String?, lines : String?, &)
  old_columns = ENV["COLUMNS"]?
  old_lines = ENV["LINES"]?

  if columns
    ENV["COLUMNS"] = columns
  else
    ENV.delete("COLUMNS")
  end
  if lines
    ENV["LINES"] = lines
  else
    ENV.delete("LINES")
  end

  yield
ensure
  if old_columns
    ENV["COLUMNS"] = old_columns
  else
    ENV.delete("COLUMNS")
  end
  if old_lines
    ENV["LINES"] = old_lines
  else
    ENV.delete("LINES")
  end
end

private def window_size_for(model : Tea::Model, options : Array(Tea::ProgramOption) = [] of Tea::ProgramOption) : Tuple(Int32, Int32)?
  program = Tea.new_program(
    model,
    Tea.with_input(IO::Memory.new("")),
    Tea.with_output(IO::Memory.new),
    Tea.without_signals,
  )
  options.each(&.call(program))

  _model, err = program.run
  raise err if err

  model.as(WindowSizeProbeModel).size
end

describe "fallback dimensions" do
  # Port of Go test TestFallbackDimensions.
  it "falls back to 80x24 for non-positive sizes" do
    with_columns_lines(nil, nil) do
      program = Tea::Program.new

      program.fallback_dimensions(0, 0).should eq({80, 24})
      program.fallback_dimensions(-10, -5).should eq({80, 24})
    end
  end

  it "preserves positive dimensions" do
    Tea::Program.new.fallback_dimensions(120, 40).should eq({120, 40})
  end

  it "fills only the non-positive dimension" do
    with_columns_lines(nil, nil) do
      program = Tea::Program.new

      program.fallback_dimensions(0, 50).should eq({80, 50})
      program.fallback_dimensions(100, 0).should eq({100, 24})
    end
  end

  it "uses COLUMNS and LINES from the process environment" do
    with_columns_lines("132", "43") do
      Tea::Program.new.fallback_dimensions(0, 0).should eq({132, 43})
    end
  end

  it "prefers the program environment" do
    with_columns_lines("200", "100") do
      program = Tea::Program.new
      program.env = Ultraviolet::Environ.new(["COLUMNS=150", "LINES=60"])

      program.fallback_dimensions(0, 0).should eq({150, 60})
    end
  end

  it "does not read the process environment when a program environment exists" do
    with_columns_lines("200", "100") do
      program = Tea::Program.new
      program.env = Ultraviolet::Environ.new(["OTHER_VAR=1"])

      program.fallback_dimensions(0, 0).should eq({80, 24})
    end
  end

  it "ignores invalid or non-positive values" do
    with_columns_lines("invalid", "-10") do
      Tea::Program.new.fallback_dimensions(0, 0).should eq({80, 24})
    end

    with_columns_lines("0", "0") do
      Tea::Program.new.fallback_dimensions(0, 0).should eq({80, 24})
    end
  end
end

describe "non-tty dimensions" do
  # Port of Go test TestProgramNonTTYDimensions.
  it "does not invent fallback dimensions for non-tty output" do
    with_columns_lines("110", "35") do
      model = WindowSizeProbeModel.new
      window_size_for(model).should eq({0, 0})
    end
  end

  it "ignores the program environment for non-tty output" do
    model = WindowSizeProbeModel.new
    window_size_for(
      model,
      [Tea.with_environment(Ultraviolet::Environ.new(["COLUMNS=150", "LINES=60"]))]
    ).should eq({0, 0})
  end

  it "preserves with_window_size for non-tty output" do
    model = WindowSizeProbeModel.new
    window_size_for(model, [Tea.with_window_size(120, 50)]).should eq({120, 50})
  end
  # Port of Go test TestReleaseRestoreTerminalClosesCancelReader
  # (tty_linux_test.go): every ReleaseTerminal/RestoreTerminal cycle replaces
  # the input cancel reader, and the replaced reader must be closed or its
  # descriptor leaks. Not parallel: it counts process-wide descriptors.
  it "closes the replaced cancel reader on restore" do
    before_count = count_open_fds
    # Skip on platforms with no descriptor table to inspect.
    pending! "no descriptor table to inspect" unless before_count

    reader, writer = IO.pipe
    begin
      model = ReadyModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(reader),
        Tea.with_output(IO::Memory.new),
      )

      done = Channel(Nil).new(1)
      spawn do
        program.run
        done.send(nil) rescue nil
      end

      select
      when model.ready.receive
      when timeout(5.seconds)
        fail "program did not start"
      end

      before = count_open_fds.not_nil!
      20.times do |i|
        program.release_terminal(false).should be_nil
        program.restore_terminal.should be_nil
      end
      after = count_open_fds.not_nil!

      program.quit
      select
      when done.receive
      when timeout(5.seconds)
        fail "program did not exit"
      end

      after.should be <= before,
        "descriptors grew from #{before} to #{after} over 20 release/restore cycles"
    ensure
      reader.close rescue nil
      writer.close rescue nil
    end
  end

  # Port of Go test TestProgramCanceledInput (upstream bc55190, v2.2.0): a real
  # pipe exercises the native cancel reader rather than the no-op fallback.
  # Stopping the program — with Kill or an external context cancel — must
  # interrupt the blocked read and must not close the borrowed input.
  #
  # Divergence: Go joins context.Canceled into the returned error; Crystal's
  # ExecutionContext carries no error value, so the port returns
  # ProgramKilledError for both paths.
  it "cancels a blocked read and leaves the borrowed input open" do
    {"context", "kill"}.each do |name|
      kill = name == "kill"
      reader, writer = IO.pipe
      begin
        context = Tea::ExecutionContext.new
        model = ReadyModel.new
        program = Tea.new_program(
          model,
          Tea.with_context(context),
          Tea.with_input(reader),
          Tea.with_output(IO::Memory.new),
          Tea.with_window_size(80, 24),
          Tea.without_signals,
        )

        result = Channel(Exception?).new(1)
        spawn { result.send(program.run[1]) }

        select
        when model.ready.receive
        when timeout(5.seconds)
          fail "event loop did not start (#{name})"
        end

        kill ? program.kill : context.cancel

        run_err = select
        when err = result.receive
          err
        when timeout(5.seconds)
          fail "program did not stop (#{name})"
        end

        run_err.should be_a(Tea::ProgramKilledError), name
        reader.closed?.should be_false, "#{name}: the borrowed input was closed"
      ensure
        reader.close rescue nil
        writer.close rescue nil
      end
    end
  end
end

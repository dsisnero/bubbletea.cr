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

# Answers terminal queries written to it by writing the replies to the
# program's input, like a real terminal would (Go's fakeTerminal).
class FakeTerminal < IO::Memory
  def initialize(@input : IO)
    super()
  end

  def write(slice : Bytes) : Nil
    super
    text = String.new(slice)
    if text.includes?(Ansi::RequestModeSynchronizedOutput)
      @input.write("\e[?2026;2$y".to_slice)
      @input.flush
    end
    if text.includes?(Ansi::RequestPrimaryDeviceAttributes)
      @input.write("\e[?62;22c".to_slice)
      @input.flush
    end
  end
end

# Records the terminal mode reports the program receives.
class ModeReportModel
  include Tea::Model

  getter ready = Channel(Nil).new(1)
  getter report = Channel(Tea::ModeReportMsg).new(1)

  def init : Tea::Cmd?
    ready = @ready
    -> : Tea::Msg? do
      ready.send(nil) rescue nil
      nil
    end
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    if msg.is_a?(Tea::ModeReportMsg)
      select
      when @report.send(msg)
      else
      end
    end
    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("")
  end
end

# Reads what is available from +io+ within +span+, or returns "".
private def read_available(io : IO, span : Time::Span) : String
  result = Channel(String).new(1)
  spawn do
    buffer = Bytes.new(256)
    count = io.read(buffer)
    result.send(String.new(buffer[0, count]))
  rescue
    result.send("")
  end

  select
  when text = result.receive
    text
  when timeout(span)
    ""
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

describe "terminal query drain" do
  # Port of Go test TestDrainQueryReplies (upstream 585149e, v2.2.0): replies to
  # queries that arrive after the input reader is cancelled must not be left in
  # the tty input for the next reader, such as an exec'd process.
  it "reads pending query replies and stops at the DA1 answer" do
    reader, writer = IO.pipe
    begin
      terminal = FakeTerminal.new(writer)
      program = Tea.new_program(
        WindowSizeProbeModel.new,
        Tea.with_input(reader),
        Tea.with_output(terminal),
      )
      program.tty_input = reader
      program.tty_output = writer

      # Still buffered, as it is when ExecProcess is returned from Init before
      # the renderer has flushed.
      program.execute_query(Ansi::RequestModeSynchronizedOutput)

      start = Time.instant
      events = program.drain_query_replies(nil)
      (Time.instant - start).should be < Tea::QUERY_DRAIN_TIMEOUT
      terminal.to_s.should contain(Ansi::RequestPrimaryDeviceAttributes)

      # The reply is returned, the DA1 reply is not.
      events.size.should eq(1)
      report = events[0].should be_a(Tea::ModeReportMsg)
      report.mode.should eq(Ansi::ModeSynchronizedOutput.value)

      # Nothing but what is typed afterwards is left for the next reader.
      writer.write("abc".to_slice)
      read_available(reader, 1.second).should eq("abc")
    ensure
      reader.close rescue nil
      writer.close rescue nil
    end
  end

  # Port of Go test TestReleaseTerminalDeliversQueryReplies: releasing the
  # terminal hands the replies it read to the program.
  it "delivers drained replies to the program" do
    reader, writer = IO.pipe
    begin
      terminal = FakeTerminal.new(writer)
      model = ModeReportModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(reader),
        Tea.with_output(terminal),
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

      # `init_terminal` derives these from the program's IO, which is a pipe
      # here, so mark them as the terminal after the program has started.
      program.tty_input = reader
      program.tty_output = writer

      program.execute_query(Ansi::RequestModeSynchronizedOutput)
      program.release_terminal(false).should be_nil

      report = select
      when received = model.report.receive
        received
      when timeout(5.seconds)
        fail "the mode report was not delivered to the program"
      end
      report.mode.should eq(Ansi::ModeSynchronizedOutput.value)

      program.quit
      select
      when done.receive
      when timeout(5.seconds)
        fail "program did not exit"
      end
    ensure
      reader.close rescue nil
      writer.close rescue nil
    end
  end

  # Port of Go test TestShutdownDrainsQueryReplies (issue #1590): a program that
  # quits right after it starts sends its queries during shutdown; their replies
  # must be read before the terminal goes back to the shell.
  it "drains replies during shutdown" do
    reader, writer = IO.pipe
    begin
      terminal = FakeTerminal.new(writer)
      program = Tea.new_program(
        WindowSizeProbeModel.new,
        Tea.with_input(reader),
        Tea.with_output(terminal),
      )
      program.tty_input = reader
      program.tty_output = writer

      program.execute_query(Ansi::RequestModeSynchronizedOutput)
      program.shutdown(false)

      terminal.to_s.should contain(Ansi::RequestPrimaryDeviceAttributes)

      writer.write("abc".to_slice)
      read_available(reader, 1.second).should eq("abc")
    ensure
      reader.close rescue nil
      writer.close rescue nil
    end
  end

  # Port of Go test TestDrainQueryRepliesNoPendingQuery: nothing outstanding
  # means nothing to drain and no DA1 request.
  it "sends nothing when no query is pending" do
    reader, writer = IO.pipe
    begin
      terminal = FakeTerminal.new(writer)
      program = Tea.new_program(
        WindowSizeProbeModel.new,
        Tea.with_input(reader),
        Tea.with_output(terminal),
      )
      program.tty_input = reader
      program.tty_output = writer

      program.drain_query_replies(nil).should be_empty
      terminal.to_s.should eq("")
    ensure
      reader.close rescue nil
      writer.close rescue nil
    end
  end

  # Port of Go test TestDrainQueryRepliesOldQuery: the reply to a query sent
  # long ago has been read by the input reader already.
  it "sends nothing when the last query is old" do
    reader, writer = IO.pipe
    begin
      terminal = FakeTerminal.new(writer)
      program = Tea.new_program(
        WindowSizeProbeModel.new,
        Tea.with_input(reader),
        Tea.with_output(terminal),
      )
      program.tty_input = reader
      program.tty_output = writer

      program.execute_query(Ansi::RequestModeSynchronizedOutput)
      sleep(Tea::QUERY_REPLY_WINDOW + 100.milliseconds)

      program.drain_query_replies(nil).should be_empty
      terminal.to_s.should eq("")
    ensure
      reader.close rescue nil
      writer.close rescue nil
    end
  end
end

require "spec"
require "../src/bubbletea"

# Port of Go's renderer_park_test.go (upstream e4d617e, v2.1.2).
#
# These specs cover the renderer stopping its frame ticker while nothing
# changes. Once the ticker is stopped, a change only reaches the output if
# whatever made it woke the renderer, so each example parks the renderer first
# and then checks that the change is drawn.

# An output that can be read while the program writes to it.
private class SafeBuffer < IO
  def initialize
    @mutex = Mutex.new
    @buf = IO::Memory.new
  end

  def read(slice : Bytes) : Int32
    raise IO::Error.new("SafeBuffer is not readable")
  end

  def write(slice : Bytes) : Nil
    @mutex.synchronize { @buf.write(slice) }
  end

  def size : Int32
    @mutex.synchronize { @buf.size }
  end

  # Everything written after the first +n+ bytes.
  def since(n : Int32) : String
    @mutex.synchronize do
      content = @buf.to_s
      n >= content.bytesize ? "" : content.byte_slice(n, content.bytesize - n)
    end
  end
end

# Records when the renderer fiber flushes, which happens once per tick of the
# frame ticker. Every other method delegates to the wrapped renderer.
private class TickRenderer
  include Tea::Renderer

  def initialize(@inner : Tea::Renderer)
    @mutex = Mutex.new
    @ticks = 0
  end

  # Number of ticks so far.
  def ticks : Int32
    @mutex.synchronize { @ticks }
  end

  def start
    @inner.start
  end

  def close : Exception?
    @inner.close
  end

  def render(view : Tea::View)
    @inner.render(view)
  end

  def flush(closing : Bool) : Tuple(Bool, Exception?)
    unless closing
      @mutex.synchronize { @ticks += 1 }
    end
    @inner.flush(closing)
  end

  def reset
    @inner.reset
  end

  def insert_above(content : String) : Exception?
    @inner.insert_above(content)
  end

  def syncd_updates=(enabled : Bool)
    @inner.syncd_updates = enabled
  end

  # ameba:disable Naming/AccessorMethodName
  def set_width_method(method : Ultraviolet::WidthMethod)
    @inner.set_width_method(method)
  end

  def set_color_profile(profile : Ultraviolet::ColorProfile)
    @inner.set_color_profile(profile)
  end

  # ameba:enable Naming/AccessorMethodName

  def resize(width : Int32, height : Int32)
    @inner.resize(width, height)
  end

  def clear_screen
    @inner.clear_screen
  end

  def clear_view
    @inner.clear_view
  end

  def write_string(content : String) : Tuple(Int32, Exception?)
    @inner.write_string(content)
  end

  def on_mouse(msg : Tea::MouseMsg) : Tea::Cmd?
    @inner.on_mouse(msg)
  end

  def reports_program_resume? : Bool
    @inner.reports_program_resume?
  end
end

# Replaces the model's view, mirroring Go's setViewMsg.
private struct SetViewMsg
  include Tea::Msg

  getter apply : Proc(Tea::View, Tea::View)

  def initialize(@apply : Proc(Tea::View, Tea::View))
  end
end

# Runs a command from inside Update, mirroring Go's runCmdMsg.
private struct RunCmdMsg
  include Tea::Msg

  getter cmd : Tea::Cmd

  def initialize(@cmd : Tea::Cmd)
  end
end

private class ParkModel
  include Tea::Model

  getter view : Tea::View

  def initialize(@view : Tea::View)
  end

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg)
    case msg
    when SetViewMsg
      @view = msg.apply.call(@view)
    when RunCmdMsg
      return {self, msg.cmd}
    end
    {self, nil}
  end
end

# An ExecCommand that does nothing.
private class NopExecCommand
  include Tea::ExecCommand

  def run : Nil
  end

  def set_stdin(reader : IO)
  end

  def set_stdout(writer : IO)
  end

  def set_stderr(writer : IO)
  end
end

private class ParkHarness
  getter program : Tea::Program
  getter output : SafeBuffer
  getter renderer : TickRenderer
  getter frame : Time::Span
  getter context : Tea::ExecutionContext
  getter done : Channel(Nil)
  getter err : Exception? = nil

  def initialize(fps : Int32 = 60)
    @output = SafeBuffer.new
    @frame = (1.0 / fps).seconds
    @done = Channel(Nil).new(1)
    @context = Tea::ExecutionContext.new

    inner = Tea::CursedRenderer.new(
      @output,
      Ultraviolet::Environ.new(["TERM=xterm-256color"]),
      80,
      24,
    )
    @renderer = TickRenderer.new(inner)

    @program = Bubbletea.new_program(
      ParkModel.new(Tea::View.new("first")),
      Tea.with_context(@context),
      Tea.with_input(IO::Memory.new("")),
      Tea.with_output(@output),
      Tea.with_fps(fps),
      Tea.with_window_size(80, 24),
    )
    @program.renderer = @renderer

    done = @done
    program = @program
    harness = self
    spawn do
      _model, err = program.run(@context)
      harness.set_err(err)
    ensure
      done.send(nil) rescue nil
    end
  end

  protected def set_err(err : Exception?)
    @err = err
  end

  # Stops the program and waits for Run to return.
  def close
    @context.cancel
    @program.kill
    select
    when @done.receive
    when timeout(5.seconds)
    end
  end

  # Waits until the renderer has stopped ticking.
  def wait_parked : Nil
    # Parked means no tick for well over a frame. The ticker runs for about
    # half a second of unchanged frames before it stops.
    quiet = @frame * 6
    deadline = Time.instant + 10.seconds
    n = @renderer.ticks
    while Time.instant < deadline
      sleep quiet
      m = @renderer.ticks
      return if m == n && n > 0
      n = m
    end
    raise "the renderer never stopped ticking"
  end

  # Waits until everything in +want+ is written after +mark+.
  def wait_output(mark : Int32, within : Time::Span, want : Array(String)) : Time::Span
    start = Time.instant
    loop do
      got = @output.since(mark)
      missing = want.find { |w| !got.includes?(w) }
      return Time.instant - start unless missing
      if Time.instant - start > within
        raise "#{missing.inspect} not written within #{within} after waking a parked renderer; got #{got.inspect}"
      end
      sleep 1.millisecond
    end
  end

  def set_view(&block : Tea::View -> Tea::View)
    @program.send(SetViewMsg.new(block))
  end

  # Waits for Run to return.
  def wait_done : Exception?
    select
    when @done.receive
      @err
    when timeout(2.seconds)
      raise "Run did not return within 2s"
    end
  end
end

private def with_park_harness(fps : Int32 = 60, &)
  harness = ParkHarness.new(fps)
  begin
    yield harness
  ensure
    harness.close
  end
end

describe "renderer parking" do
  it "stops ticking when idle" do
    with_park_harness do |h|
      h.wait_output(0, 5.seconds, ["first"])
      h.wait_parked

      n = h.renderer.ticks
      sleep 1.second
      (h.renderer.ticks - n).should eq(0)
    end
  end

  it "wakes for every kind of work" do
    # Each case is a proc because Crystal's hashes need a single value type;
    # name -> {action, want} keeps the table readable.
    table = [
      {
        "content",
        ->(h : ParkHarness) { h.set_view { |v| v.set_content("second") } },
        ["second"] of String,
      },
      {
        "Println",
        ->(h : ParkHarness) { h.program.send(RunCmdMsg.new(Tea.println("printed"))) },
        ["printed"] of String,
      },
      {
        "raw",
        ->(h : ParkHarness) { h.program.send(RunCmdMsg.new(Tea.raw("\e]2;raw\a"))) },
        ["\e]2;raw\a"] of String,
      },
      {
        "exec",
        ->(h : ParkHarness) { h.program.send(RunCmdMsg.new(Tea.exec(NopExecCommand.new, nil))) },
        [Ansi::SetModeBracketedPaste, "first"] of String,
      },
    ]

    table.each do |name, action, want|
      with_park_harness do |h|
        h.wait_output(0, 5.seconds, ["first"])
        h.wait_parked

        mark = h.output.size
        action.call(h)
        h.wait_output(mark, 2.seconds, want)
      end
    end
  end

  it "draws the final frame when quitting while parked" do
    with_park_harness do |h|
      h.wait_parked

      mark = h.output.size
      h.set_view { |v| v.set_content("last") }
      h.program.quit
      h.wait_done.should be_nil
      h.output.since(mark).should contain("last")
    end
  end
end

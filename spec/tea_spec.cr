require "spec"
require "file_utils"
require "../src/bubbletea"

# Test message types
struct CtxImplodeMsg
  include Tea::Msg
  property cancel_proc : Proc(Nil)

  def initialize(@cancel_proc : Proc(Nil))
  end
end

struct IncrementMsg
  include Tea::Msg
end

struct PanicMsg
  include Tea::Msg
end

struct ImmediateLoopMsg
  include Tea::Msg
end

# Test model for mouse race tests (port of TestCursedRenderer_mouseVsFlush)
class MouseRaceModel
  include Tea::Model

  property counter = 0

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    case msg
    when Tea::MouseClickMsg, Tea::MouseMotionMsg, Tea::MouseWheelMsg
      @counter += 1
    end
    {self, nil}
  end

  def view : Tea::View
    v = Tea::View.new("tick-#{@counter}\n")
    v.mouse_mode = Tea::MouseMode::CellMotion
    v
  end
end

# Quits as soon as it starts, so a program can be run to completion.
# Port of Go's quitModel.
class QuitImmediatelyModel
  include Tea::Model

  def init : Tea::Cmd?
    Tea.quit
  end

  def update(msg : Tea::Msg)
    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("")
  end
end

# Quits once it has seen a WindowSizeMsg, and reports whether that message
# reached Update, so a spec can tell a real run from a torn-down one.
# Port of Go's runTwiceModel.
class RunTwiceModel
  include Tea::Model

  property? updated = false

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg)
    if msg.is_a?(Tea::WindowSizeMsg)
      @updated = true
      return {self, Tea.quit}
    end
    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("hello")
  end
end

# Test model for tea tests
class TestModel
  include Tea::Model

  property? executed = false
  property counter = 0
  property? panic_on_update = false

  def initialize
  end

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    case msg
    when CtxImplodeMsg
      msg.cancel_proc.call
      sleep 100.milliseconds
    when IncrementMsg
      @counter += 1
    when Tea::KeyPressMsg
      case msg.to_s
      when "q", "ctrl+c"
        return {self, Tea.quit}
      end
    when PanicMsg
      raise "testing panic behavior"
    end

    {self, nil}
  end

  def view : Tea::View
    @executed = true
    Tea::View.new("success")
  end
end

class ImmediateLoopModel
  include Tea::Model

  def init : Tea::Cmd?
    immediate_cmd
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    case msg
    when ImmediateLoopMsg
      {self, immediate_cmd}
    when Tea::KeyPressMsg
      return {self, Tea.quit} if msg.keystroke == "q"
      {self, nil}
    else
      {self, nil}
    end
  end

  def view : Tea::View
    Tea::View.new("looping")
  end

  private def immediate_cmd : Tea::Cmd
    -> do
      # Small delay to yield control and prevent tight loop
      # In Crystal, fibers need to yield; Go goroutines are preemptive
      sleep 1.millisecond
      ImmediateLoopMsg.new.as(Tea::Msg?)
    end
  end
end

class InitialWindowSizeModel
  include Tea::Model

  getter window_size_msg : Tea::WindowSizeMsg? = nil

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    case msg
    when Tea::WindowSizeMsg
      @window_size_msg = msg
      {self, Tea.quit}
    else
      {self, nil}
    end
  end

  def view : Tea::View
    Tea::View.new("size-check")
  end
end

# Raises on every non-closing flush, simulating a renderer that crashes inside
# the ticker fiber started by Program#start_renderer (Go's flushPanicRenderer).
class FlushPanicRenderer < Tea::NilRenderer
  def flush(closing : Bool) : Tuple(Bool, Exception?)
    raise "flushPanicRenderer" unless closing

    {false, nil}
  end
end

# Output whose writes take time, so a program's shutdown stays open long enough
# for a spec to land a signal inside it (see the signal-lifetime spec).
class SlowOutput < IO::Memory
  def initialize(@delay : Time::Span)
    super()
  end

  def write(slice : Bytes) : Nil
    sleep @delay
    super
  end
end

# Fails every write, like Go's failWriter (upstream 9c65983).
class FailWriter < IO::Memory
  def write(slice : Bytes) : Nil
    raise IO::Error.new("disk full")
  end
end

# Fails the first write and succeeds after that, so one program can be run
# twice: the failed run, then a working one.
class OnceFailWriter < IO::Memory
  @failed = false

  def write(slice : Bytes) : Nil
    unless @failed
      @failed = true
      raise IO::Error.new("disk full")
    end

    super
  end
end

# Fails only the writes that print a line above the program (Go's
# printFailWriter).
class PrintFailWriter < IO::Memory
  def write(slice : Bytes) : Nil
    raise IO::Error.new("broken pipe") if String.new(slice).includes?("printed line")

    super
  end
end

# Draws a line and quits as soon as it starts (Go's helloQuitModel).
class HelloQuitModel
  include Tea::Model

  def init : Tea::Cmd?
    Tea.quit
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("hello")
  end
end

# Prints a line above the program and quits (Go's print-error test model).
class PrintQuitModel
  include Tea::Model

  def init : Tea::Cmd?
    -> : Tea::Msg? { Tea::SequenceMsg.new([Tea.println("printed line"), Tea.quit]) }
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("hello")
  end
end

# Renders once and then keeps running until something interrupts it.
class SignalModel
  include Tea::Model

  getter first_view = Channel(Nil).new(1)

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg) : Tuple(Tea::Model, Tea::Cmd?)
    {self, nil}
  end

  def view : Tea::View
    select
    when @first_view.send(nil)
    else
    end
    Tea::View.new("signal parity")
  end
end

private def new_noninteractive_program(model : Tea::Model, ctx : Tea::ExecutionContext) : Tea::Program
  Tea.new_program(
    model,
    Tea.with_input(nil),
    Tea.with_output(IO::Memory.new),
    Tea.without_renderer,
    Tea.without_signals,
    Tea.with_context(ctx),
  )
end

describe "Tea" do
  describe "window size parity" do
    it "delivers initial WindowSizeMsg from with_window_size without tty" do
      model = InitialWindowSizeModel.new
      output = IO::Memory.new
      program = Tea.new_program(
        model,
        Tea.with_input(nil),
        Tea.with_output(output),
        Tea.with_window_size(80, 24),
        Tea.without_signals,
        Tea.without_renderer
      )

      _result, err = program.run
      err.should be_nil

      msg = model.window_size_msg
      msg.should_not be_nil
      msg.try &.width.should eq(80)
      msg.try &.height.should eq(24)
    end
  end

  describe "scheduler fairness" do
    it "processes quit input while immediate commands are looping" do
      model = ImmediateLoopModel.new
      output = IO::Memory.new
      program = Tea.new_program(
        model,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(output),
        Tea.with_window_size(80, 24),
        Tea.without_signals,
      )

      done = Channel(Exception?).new(1)
      spawn do
        _result, err = program.run
        done.send(err)
      end

      spawn do
        sleep 25.milliseconds
        program.send(Tea.key('q'))
      end

      select
      when err = done.receive
        err.should be_nil
      when timeout(2.seconds)
        program.quit
        fail("program did not process quit under immediate command load")
      end
    end
  end

  describe "mouse concurrency" do
    it "handles concurrent mouse events without data race" do
      # Port of Go test TestCursedRenderer_mouseVsFlush.
      # Regression test for https://github.com/charmbracelet/bubbletea/issues/1690:
      # on_mouse touches last_view while flush renders concurrently.
      reader, writer = IO.pipe
      model = MouseRaceModel.new
      output = IO::Memory.new

      program = Tea.new_program(
        model,
        Tea.with_context(Tea::ExecutionContext.new),
        Tea.with_input(reader),
        Tea.with_output(output),
        Tea.with_environment(
          Ultraviolet::Environ.new([
            "TERM=xterm-256color",
            "TERM_PROGRAM=Apple_Terminal",
          ])
        ),
        Tea.without_signals,
        Tea.with_window_size(80, 24),
      )

      begin
        done = Channel(Exception?).new(1)
        spawn do
          _, err = program.run
          done.send(err)
        end

        sleep 150.milliseconds

        100.times do |i|
          case i % 4
          when 0
            program.send(Tea.mouse_click(i % 80, i % 24, Ultraviolet::MouseButton::Left))
          when 1
            program.send(Tea.mouse_motion(i % 80, i % 24))
          when 2
            program.send(Tea.mouse_wheel(i % 80, i % 24, Ultraviolet::MouseButton::WheelUp))
          else
            program.send(Tea.mouse_release(i % 80, i % 24, Ultraviolet::MouseButton::Left))
          end
        end

        program.quit

        select
        when err = done.receive
          err.should be_nil
        when timeout(5.seconds)
          fail("program did not exit after Quit")
        end
      ensure
        writer.close
      end
    end
  end

  describe "signals" do
    # Port of Go test TestHandleSignalsCatchesSecondSignalDuringShutdown
    # (upstream 7dd9c4c, v2.2.0, issue #1849): the SIGINT trap stays installed
    # until Run returns, so a second SIGINT that arrives while the terminal is
    # being restored is caught and dropped. Surviving is the assertion: with the
    # traps restored when shutdown starts, the runtime's default action would
    # terminate this process before `run` returned.
    it "keeps catching SIGINT while the program shuts down" do
      model = SignalModel.new
      # Slow writes keep the restore window open: stop_renderer flushes the last
      # frame and the epilogue before Run returns.
      program = Tea.new_program(
        model,
        Tea.with_input(nil),
        Tea.with_output(SlowOutput.new(300.milliseconds)),
      )

      finished = Channel(Exception?).new(1)
      spawn { finished.send(program.run[1]) }

      select
      when model.first_view.receive
      when timeout(5.seconds)
        fail "the program never rendered; SIGINT would hit the default handler"
      end

      Process.signal(Signal::INT, Process.pid)

      # @running drops at the start of shutdown, before the terminal is
      # restored, so a signal sent now lands inside the window that must still
      # be covered by the program's trap.
      deadline = Time.instant + 5.seconds
      until !program.running?
        fail "the program did not start shutting down" if Time.instant > deadline
        sleep 1.millisecond
      end
      Process.signal(Signal::INT, Process.pid)

      result = select
      when err = finished.receive
        err
      when timeout(5.seconds)
        fail "the program did not finish after SIGINT"
      end

      result.should be_a(Tea::InterruptedError)
    end
  end

  describe "write errors" do
    # Port of Go test TestTeaRunReturnsWriteError (upstream 9c65983): a failed
    # write to the output is returned from Run, and it is not a killed program.
    it "returns the output write error from run" do
      context = Tea::ExecutionContext.new
      program = Tea.new_program(
        TestModel.new,
        Tea.with_context(context),
        Tea.with_input(IO::Memory.new("q")),
        Tea.with_output(FailWriter.new),
      )

      result = Channel(Exception?).new(1)
      spawn { result.send(program.run[1]) }

      run_err = select
      when err = result.receive
        err
      when timeout(5.seconds)
        context.cancel
        fail "run did not return"
      end

      run_err.should be_a(IO::Error)
      run_err.not_nil!.to_s.should contain("disk full")
    end

    # Port of Go test TestTeaRunWriteErrorDoesNotCarryOver: a write error belongs
    # to the run it happened in, so running the program again with a working
    # output returns no error and writes the view.
    it "does not carry a write error into the next run" do
      output = OnceFailWriter.new
      program = Tea.new_program(
        HelloQuitModel.new,
        Tea.with_input(nil),
        Tea.with_output(output),
        Tea.with_window_size(80, 24),
      )

      _, first = program.run
      first.should_not be_nil
      first.not_nil!.to_s.should contain("disk full")

      # The error belonged to the first run: the second one starts clean.
      _, second = program.run
      second.should be_nil
    end

    # Port of Go test TestTeaRunReturnsPrintWriteError: failing to print a line
    # above the program is a write error too.
    it "returns the write error from a printed line" do
      program = Tea.new_program(
        PrintQuitModel.new,
        Tea.with_input(nil),
        Tea.with_output(PrintFailWriter.new),
      )

      _, run_err = program.run
      run_err.should be_a(IO::Error)
      run_err.not_nil!.to_s.should contain("broken pipe")
    end
  end

  describe "Model" do
    # Port of Go test TestTeaModel.
    it "runs basic program" do
      buf = IO::Memory.new
      input = IO::Memory.new("q")

      ctx = Tea::ExecutionContext.new

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_context(ctx),
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      _result, err = program.run

      err.should be_nil
      buf.size.should be > 0
    end

    # Port of Go test TestTeaQuit.
    it "quits on command" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      # Start program in separate fiber
      spawn do
        # Wait for view to be executed
        until model.executed?
          Fiber.yield
        end
        program.quit
      end

      _result, err = program.run

      err.should be_nil
    end

    # Port of Go test TestTeaWaitQuit.
    it "waits for quit" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      prog_started = Channel(Nil).new
      wait_started = Channel(Nil).new
      err_chan = Channel(Exception?).new(1)
      waiter_done = Channel(Nil).new(5)

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      # Start program
      spawn do
        _, err = program.run
        err_chan.send(err)
      end

      # Wait for program to start
      spawn do
        until model.executed?
          Fiber.yield
        end
        prog_started.send(nil)

        wait_started.receive
        sleep 50.milliseconds
        program.quit
      end

      prog_started.receive

      # Multiple waiters
      5.times do
        spawn do
          program.wait
          waiter_done.send(nil)
        end
      end

      wait_started.send(nil)
      5.times { waiter_done.receive }

      err = err_chan.receive
      err.should be_nil
    end

    # Port of Go test TestTeaWaitKill.
    it "waits for kill" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      prog_started = Channel(Nil).new
      wait_started = Channel(Nil).new
      err_chan = Channel(Exception?).new(1)
      waiter_done = Channel(Nil).new(5)

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      # Start program
      spawn do
        _, err = program.run
        err_chan.send(err)
      end

      # Wait for program to start then kill
      spawn do
        until model.executed?
          Fiber.yield
        end
        prog_started.send(nil)

        wait_started.receive
        sleep 50.milliseconds
        program.kill
      end

      prog_started.receive

      # Multiple waiters
      5.times do
        spawn do
          program.wait
          waiter_done.send(nil)
        end
      end

      wait_started.send(nil)
      5.times { waiter_done.receive }

      err = err_chan.receive
      err.should be_a(Tea::ProgramKilledError)
    end

    # Port of Go test TestTeaWithFilter.
    it "filters messages" do
      [0_u32, 1_u32, 2_u32].each do |prevent_count|
        buf = IO::Memory.new
        input = IO::Memory.new("")
        model = TestModel.new
        shutdowns = Atomic(UInt32).new(0_u32)

        program = Tea.new_program(
          model,
          Tea.with_input(input),
          Tea.with_output(buf),
          Tea.without_signals,
          Tea.with_filter do |_model, msg|
            if msg.is_a?(Tea::QuitMsg) && shutdowns.get < prevent_count
              shutdowns.add(1_u32)
              nil
            else
              msg
            end
          end
        )

        spawn do
          while shutdowns.get <= prevent_count
            sleep 1.millisecond
            program.quit
          end
        end

        _, err = program.run

        err.should be_nil
        shutdowns.get.should eq(prevent_count)
      end
    end

    # Port of Go test TestTeaContext.
    it "handles context cancellation" do
      ctx = Tea::ExecutionContext.new

      model = TestModel.new
      program = new_noninteractive_program(model, ctx)

      spawn do
        until model.executed?
          Fiber.yield
        end
        ctx.cancel
      end

      _, err = program.run

      err.should be_a(Tea::ProgramKilledError)
    end

    # Port of Go test TestTeaContextImplodeDeadlock.
    it "handles context implosion without deadlock" do
      ctx = Tea::ExecutionContext.new

      model = TestModel.new
      program = new_noninteractive_program(model, ctx)

      spawn do
        until model.executed?
          Fiber.yield
        end
        program.send(CtxImplodeMsg.new(-> { ctx.cancel }))
      end

      _, err = program.run

      err.should be_a(Tea::ProgramKilledError)
    end

    # Port of Go test TestTeaContextBatchDeadlock.
    it "handles batch message without deadlock" do
      ctx = Tea::ExecutionContext.new

      inc_cmd = -> {
        ctx.cancel
        IncrementMsg.new.as(Tea::Msg?)
      }

      model = TestModel.new
      program = new_noninteractive_program(model, ctx)

      spawn do
        until model.executed?
          Fiber.yield
        end
        batch = Tea::BatchMsg.new(Array(Tea::Cmd).new(100) { inc_cmd })
        program.send(batch)
      end

      _, err = program.run

      err.should be_a(Tea::ProgramKilledError)
    end

    # Port of Go test TestTeaBatchMsg.
    it "handles batch messages" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      inc_cmd = -> { IncrementMsg.new.as(Tea::Msg?) }

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      spawn do
        batch = Tea::BatchMsg.new([inc_cmd, inc_cmd] of Tea::Cmd)
        program.send(batch)

        until model.counter >= 2
          sleep 1.millisecond
        end
        program.quit
      end

      _, err = program.run

      err.should be_nil
      model.counter.should eq 2
    end

    # Port of Go test TestTeaSequenceMsg.
    it "handles sequence messages" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      inc_cmd = -> { IncrementMsg.new.as(Tea::Msg?) }

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      spawn do
        seq = Tea::SequenceMsg.new([inc_cmd, inc_cmd, Tea.quit] of Tea::Cmd)
        program.send(seq)
      end

      _, err = program.run

      err.should be_nil
      model.counter.should eq 2
    end

    # Port of Go test TestTeaSequenceMsgWithBatchMsg.
    it "handles sequence with batch messages" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      inc_cmd = -> { IncrementMsg.new.as(Tea::Msg?) }
      batch_cmd = -> { Tea::BatchMsg.new([inc_cmd, inc_cmd] of Tea::Cmd).as(Tea::Msg?) }

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      spawn do
        seq = Tea::SequenceMsg.new([batch_cmd, inc_cmd, Tea.quit] of Tea::Cmd)
        program.send(seq)
      end

      _, err = program.run

      err.should be_nil
      model.counter.should eq 3
    end

    # Port of Go test TestTeaNestedSequenceMsg.
    it "handles nested sequence messages" do
      buf = IO::Memory.new
      input = IO::Memory.new("")

      inc_cmd = -> { IncrementMsg.new.as(Tea::Msg?) }

      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(input),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      spawn do
        seq = Tea::SequenceMsg.new([
          inc_cmd,
          -> { Tea.sequence([inc_cmd, inc_cmd, Tea.batch([inc_cmd, inc_cmd])]).not_nil!.call.as(Tea::Msg?) },
          Tea.quit,
        ] of Tea::Cmd)
        program.send(seq)
      end

      _, err = program.run

      err.should be_nil
      model.counter.should eq 5
    end

    # Port of Go test TestTeaSend.
    it "sends messages" do
      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(IO::Memory.new),
        Tea.without_signals,
      )

      # Sending before start is a blocking operation
      spawn do
        program.send(Tea::QuitMsg.new)
      end

      _, err = program.run

      err.should be_nil

      # Sending after quit is a no-op
      program.send(Tea::QuitMsg.new)
    end

    it "delivers messages sent before the program starts" do
      # Go's Program.Send blocks on the loop's channel, so a message sent before
      # Run is delivered once the loop starts. Recreating the channel inside run
      # dropped everything queued before the loop existed.
      buf = IO::Memory.new
      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(buf),
        Tea.without_signals,
      )

      program.send(IncrementMsg.new)

      spawn do
        sleep 50.milliseconds
        program.send(Tea::QuitMsg.new)
      end

      _, err = program.run

      err.should be_nil
      model.counter.should eq 1
    end

    # Port of Go test TestTeaNoRun.
    it "creates program without running" do
      buf = IO::Memory.new
      input = IO::Memory.new

      model = TestModel.new
      program = Tea::Program.new(model)

      # Just creating a program without running should not panic
      program.should be_a(Tea::Program)
    end

    # Port of Go test TestTeaPanic.
    it "handles panics" do
      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(IO::Memory.new),
        Tea.without_signals,
      )

      spawn do
        until model.executed?
          Fiber.yield
        end
        program.send(PanicMsg.new)
      end

      _, err = program.run

      err.should be_a(Tea::ProgramKilledError)
      err.not_nil!.cause.should be_a(Tea::ProgramPanicError)
    end

    # Port of Go test TestTeaRendererFlushPanic (upstream 7ab4335, v2.2.0,
    # issue #1848): a renderer that panics inside the ticker fiber must restore
    # the terminal and stop the program instead of crashing it. Go returns
    # errors.Join(ErrProgramPanic, ErrProgramKilled); the port wraps the panic
    # error in the killed error everywhere else, so it does here too.
    it "restores the terminal when the renderer raises in the ticker" do
      program = Tea.new_program(
        TestModel.new,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(IO::Memory.new),
        Tea.with_fps(120),
        Tea.without_signals,
      )
      program.renderer = FlushPanicRenderer.new

      _, err = program.run

      err.should be_a(Tea::ProgramKilledError)
      err.not_nil!.cause.should be_a(Tea::ProgramPanicError)
    end

    it "catches panics in nested command batches" do
      # Port of Go test TestTeaGoroutinePanic: a panic raised by commands inside
      # a BatchMsg of nested Batch/Sequence messages must terminate the program
      # with a panic error instead of hanging or crashing the process.
      model = TestModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(IO::Memory.new),
        Tea.without_signals,
      )

      panic_cmd = -> : Tea::Msg? { raise "testing goroutine panic behavior" }

      spawn do
        until model.executed?
          Fiber.yield
        end

        commands = Array(Tea::Cmd).new(10)
        5.times do
          commands << -> : Tea::Msg? { Tea::SequenceMsg.new([panic_cmd]) }
          commands << -> : Tea::Msg? { Tea::BatchMsg.new([panic_cmd]) }
        end
        program.send(Tea::BatchMsg.new(commands))
      end

      _, err = program.run

      err.should be_a(Tea::ProgramKilledError)
      err.not_nil!.cause.should be_a(Tea::ProgramPanicError)
    end
    # Port of Go test TestKillDuringStartupRace: a Kill issued while Run is
    # still initializing must still stop the program.
    it "stops a program killed during startup" do
      100.times do
        program = Tea.new_program(
          TestModel.new,
          Tea.with_input(IO::Memory.new("")),
          Tea.with_output(IO::Memory.new),
          Tea.without_signals,
        )

        done = Channel(Nil).new(1)
        spawn do
          program.run
          done.send(nil) rescue nil
        end

        program.kill

        select
        when done.receive
        when timeout(1.second)
          fail "program did not stop"
        end
      end
    end

    # Port of Go test TestProgramPrintAfterExit: printing after the program
    # exited must not block.
    it "does not block when printing after exit" do
      buf = IO::Memory.new
      program = Tea.new_program(
        TestModel.new,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(buf),
      )

      spawn { program.quit }
      _model, err = program.run
      err.should be_nil

      done = Channel(Nil).new(1)
      spawn do
        program.println("after exit")
        program.printf("after %s", "exit")
        done.send(nil) rescue nil
      end

      select
      when done.receive
      when timeout(100.milliseconds)
        fail "print blocked after the program exited"
      end
    end

    # Port of Go test TestTeaRunTwice: a Program can be run again after the
    # first Run returned.
    it "can be run twice" do
      model = RunTwiceModel.new
      program = Tea.new_program(
        model,
        Tea.with_input(IO::Memory.new("")),
        Tea.with_output(IO::Memory.new),
      )

      run = ->(which : String) do
        done = Channel(Exception?).new(1)
        spawn do
          _model, err = program.run
          done.send(err)
        end
        select
        when err = done.receive
          err.should be_nil, "#{which} run raised #{err}"
        when timeout(30.seconds)
          fail "#{which} run: Run did not return"
        end
      end

      run.call("first")
      model.updated = false

      run.call("second")
      model.updated?.should be_true
    end

    # Port of Go test TestProgramClosesTraceFile.
    it "closes the trace file after Run" do
      temp_dir = File.tempname("tea-trace")
      Dir.mkdir_p(temp_dir)
      trace_path = File.join(temp_dir, "trace.log")
      begin
        old_trace = ENV["TEA_TRACE"]?
        ENV["TEA_TRACE"] = trace_path
        begin
          program = Tea.new_program(
            QuitImmediatelyModel.new,
            Tea.with_input(nil),
            Tea.with_output(IO::Memory.new),
            Tea.without_renderer,
          )
          _model, err = program.run
          err.should be_nil

          logger = program.logger.should be_a(Tea::FileLogger)
          logger = program.logger.as(Tea::FileLogger)
          expect_raises(IO::Error) { logger.io.write("x".to_slice) }
        ensure
          if old_trace
            ENV["TEA_TRACE"] = old_trace
          else
            ENV.delete("TEA_TRACE")
          end
        end
      ensure
        FileUtils.rm_rf(temp_dir) if Dir.exists?(temp_dir)
      end
    end
  end
end

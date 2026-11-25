require "spec"
require "../src/bubbletea"

# Port of Go's quit_lifecycle_test.go (upstream v2.1.2).

private class QuitLifecycleModel
  include Tea::Model

  @on_init : Proc(Nil)?
  @on_update : Proc(Tea::Msg, Tea::Cmd?)?

  def initialize(@on_init : Proc(Nil)? = nil, @on_update : Proc(Tea::Msg, Tea::Cmd?)? = nil)
  end

  def init : Tea::Cmd?
    @on_init.try &.call
    nil
  end

  def update(msg : Tea::Msg)
    if handler = @on_update
      {self, handler.call(msg)}
    else
      {self, nil}
    end
  end

  def view : Tea::View
    Tea::View.new("running")
  end
end

# Waits for a rendezvous operation, failing instead of hanging.
private def await_quit_lifecycle(done : Channel(Nil), operation : String) : Nil
  select
  when done.receive
  when timeout(3.seconds)
    fail "timed out waiting for #{operation}"
  end
end

private def signal(done : Channel(Nil))
  done.send(nil) rescue nil
end

describe "Quit lifecycle" do
  it "does not cancel an unstarted program" do
    # Port of Go test TestProgramQuitUnstarted.
    [nil, QuitLifecycleModel.new].each do |model|
      context = Tea::ExecutionContext.new
      program = Tea.new_program(model || QuitLifecycleModel.new, Tea.with_context(context))

      done = Channel(Nil).new(1)
      spawn do
        program.quit
        program.quit
        signal(done)
      end
      await_quit_lifecycle(done, "unstarted Quit")

      context.cancelled?.should be_false
    end
  end

  it "preserves messages when Quit precedes Run" do
    # Port of Go test TestProgramQuitBeforeRunPreservesMessages.
    received = false
    model = QuitLifecycleModel.new(on_update: ->(msg : Tea::Msg) : Tea::Cmd? do
      if msg.is_a?(Tea::Value(String)) && msg.value == "work"
        received = true
        Tea.quit
      else
        nil
      end
    end)

    program = Tea.new_program(
      model,
      Tea.with_input(nil),
      Tea.with_output(IO::Memory.new),
      Tea.without_renderer,
    )

    done = Channel(Nil).new(1)
    spawn do
      program.quit
      signal(done)
    end
    await_quit_lifecycle(done, "pre-run Quit")

    spawn { program.send(Tea::Value.new("work")) }
    _result, err = program.run
    err.should be_nil
    received.should be_true
  end

  it "quits gracefully during model initialization" do
    # Port of Go test TestProgramQuitDuringInitialization.
    context = Tea::ExecutionContext.new
    initialized = Channel(Nil).new(1)
    resume_init = Channel(Nil).new(1)

    model = QuitLifecycleModel.new(on_init: -> : Nil do
      signal(initialized)
      select
      when resume_init.receive
      when timeout(5.seconds)
      end
    end)

    program = Tea.new_program(
      model,
      Tea.with_context(context),
      Tea.with_input(nil),
      Tea.with_output(IO::Memory.new),
      Tea.without_renderer,
    )

    run_done = Channel(Exception?).new(1)
    spawn do
      _model, err = program.run
      run_done.send(err)
    end
    await_quit_lifecycle(initialized, "model initialization")

    quit_done = Channel(Nil).new(1)
    spawn do
      program.quit
      signal(quit_done)
    end
    resume_init.send(nil)

    await_quit_lifecycle(quit_done, "Quit during initialization")
    run_err = nil
    select
    when err = run_done.receive
      run_err = err
    when timeout(3.seconds)
      fail "timed out waiting for Run to return"
    end
    run_err.should be_nil
  end

  it "lets a filter reject a Quit message" do
    # Port of Go test TestProgramQuitRespectsFilter.
    context = Tea::ExecutionContext.new
    reject_quit = true
    filtered = Channel(Nil).new(1)
    processed = Channel(Nil).new(1)

    model = QuitLifecycleModel.new(on_update: ->(msg : Tea::Msg) : Tea::Cmd? do
      if msg.is_a?(Tea::Value(String)) && msg.value == "work"
        signal(processed)
      end
      nil
    end)

    program = Tea.new_program(
      model,
      Tea.with_context(context),
      Tea.with_input(nil),
      Tea.with_output(IO::Memory.new),
      Tea.without_renderer,
      Tea.with_filter do |_model, msg|
        if msg.is_a?(Tea::QuitMsg) && reject_quit
          signal(filtered)
          nil
        else
          msg
        end
      end,
    )

    run_done = Channel(Exception?).new(1)
    spawn do
      _model, err = program.run
      run_done.send(err)
    end

    spawn { program.send(Tea::Value.new("work")) }
    await_quit_lifecycle(processed, "active program")

    program.quit
    await_quit_lifecycle(filtered, "rejected Quit")
    context.cancelled?.should be_false

    reject_quit = false
    program.quit

    run_err = nil
    select
    when err = run_done.receive
      run_err = err
    when timeout(3.seconds)
      fail "timed out waiting for an accepted Quit"
    end
    run_err.should be_nil
  end

  it "delivers a message sent before Run" do
    # Port of Go test TestProgramSendBeforeRunStillWaits, minus the blocking
    # half: Crystal's message channel is buffered, so Send returns instead of
    # waiting for the event loop, but the message is still delivered. See
    # plans/parity.md for the divergence.
    received = false
    model = QuitLifecycleModel.new(on_update: ->(msg : Tea::Msg) : Tea::Cmd? do
      if msg.is_a?(Tea::Value(String)) && msg.value == "work"
        received = true
        Tea.quit
      else
        nil
      end
    end)

    program = Tea.new_program(
      model,
      Tea.with_input(nil),
      Tea.with_output(IO::Memory.new),
      Tea.without_renderer,
    )

    program.send(Tea::Value.new("work"))
    _result, err = program.run
    err.should be_nil
    received.should be_true
  end
end

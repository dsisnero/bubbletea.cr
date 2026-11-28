require "./spec_helper"

# Startup and shutdown control sequences, asserted byte for byte against Go.
#
# The expected bytes are a Go capture of the same program with the same empty
# environment (`bubbletea-examples/goldens/quickquit`, upstream 38ddf5f, the
# current port baseline). They
# pin what teatest's `lib_issues/bubbletea.4` reported as differing: the
# prologue, keyboard-enhancement negotiation, the frame, the epilogue, and where
# the startup capability query (`ESC[?2026$p ESC[?2027$p`) lands.
#
# The query is queued in the program's output buffer and flushed by whichever
# comes first: a renderer tick (then it precedes the frame) or
# `restore_terminal_state` at shutdown (then it follows the epilogue). A program
# that quits on its first message, before any tick, is the second case — and Go
# produces exactly these bytes for it, so the ordering is parity, not a race
# artifact (teatest's `lib_issues/bubbletea.5`).
private class SequenceProbeModel
  include Tea::Model

  def init : Tea::Cmd?
    nil
  end

  def update(msg : Tea::Msg)
    return {self, Tea.quit} if msg.is_a?(Tea::EnvMsg)

    {self, nil}
  end

  def view : Tea::View
    Tea::View.new("hello")
  end
end

private def capture_sequences : Bytes
  output = IO::Memory.new
  program = Bubbletea.new_program(
    SequenceProbeModel.new,
    Tea.with_input(IO::Memory.new("")),
    Tea.with_output(output),
    Tea.without_signals,
    # An empty environment makes the capability-query predicate true regardless
    # of the machine, so the expected bytes are stable.
    Tea.with_environment(Ultraviolet::Environ.new([] of String)),
    Tea.with_window_size(80, 24),
  )

  _model, err = program.run
  raise err if err
  output.to_slice
end

describe "startup and shutdown control sequences" do
  it "matches Go for a program that quits before the first frame tick" do
    expected = "\e[?25l\e[?2004h\e[>4;2m\e[>1u\r\e[Jhello" \
               "\e[>4m\e[<1u\r\e[J\e[?25h\e[?2004l" \
               "\e[?2026$p\e[?2027$p"
    String.new(capture_sequences).should eq expected
  end

  it "produces identical bytes across repeated runs" do
    reference = capture_sequences
    10.times do
      capture_sequences.should eq reference
    end
  end
end

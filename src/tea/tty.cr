# TTY handling for Tea v2-exp
# Ported from Go tty.go, tty_unix.go, tty_windows.go
# Provides terminal initialization, raw mode, and TTY operations

module Tea
  # INPUT_READ_LOOP_TIMEOUT bounds how long shutdown waits for a cancelled
  # input loop before leaving the reader's cleanup to the loop itself (Go's
  # inputReadLoopTimeout).
  INPUT_READ_LOOP_TIMEOUT = 500.milliseconds

  # QUERY_DRAIN_TIMEOUT bounds how long #drain_query_replies waits for the
  # terminal to answer.
  QUERY_DRAIN_TIMEOUT = 500.milliseconds

  # QUERY_REPLY_WINDOW is how long after a query its reply may still be on its
  # way. The input reader reads replies that arrive later than that.
  QUERY_REPLY_WINDOW = 1.second

  # SuspendMsg signals the program should suspend (Ctrl+Z)
  struct SuspendMsg
    include Msg
  end

  # ResumeMsg signals the program has resumed from suspend
  struct ResumeMsg
    include Msg
  end

  # TTY module for terminal operations
  module TTY
    # Open the terminal TTY for reading and writing
    # Returns {input_io, output_io}
    def self.open : {IO, IO}
      Ultraviolet.open_tty
    end

    # Check if the given IO is a terminal
    def self.terminal?(io : IO) : Bool
      io.is_a?(IO::FileDescriptor) && io.tty?
    end

    # Get the file descriptor from an IO
    def self.fd(io : IO) : Int32?
      io.as?(IO::FileDescriptor).try(&.fd)
    end
  end

  # Extend Program class with TTY functionality
  class Program
    @console : Ultraviolet::Console? = nil

    # TTY input/output file descriptors. Exposed so specs can drive the
    # terminal-query drain, which only runs for a real TTY (Go's in-package
    # tests assign `p.ttyInput`/`p.ttyOutput` the same way).
    property tty_input : IO::FileDescriptor? = nil
    property tty_output : IO::FileDescriptor? = nil

    # Previous TTY states for restoration
    @previous_tty_input_state : Ultraviolet::TtyState? = nil
    @previous_output_state : Ultraviolet::TtyState? = nil

    # Input reading
    @cancel_reader : Ultraviolet::CancelReader? = nil
    @input_scanner : Ultraviolet::TerminalReader? = nil
    @read_loop_done : Channel(Nil)? = nil
    @reader_stop : Channel(Nil)? = nil

    # Terminal dimensions
    @pixel_width : Int32 = 0
    @pixel_height : Int32 = 0

    # Suspension support flag
    SUSPEND_SUPPORTED = true

    # Suspend the program (send SIGTSTP)
    def suspend
      # Release terminal before suspending
      if release_terminal(true)
        # If we can't release input, abort
        return
      end

      # Suspend the process
      suspend_process

      # Restore terminal after resuming
      restore_terminal rescue nil

      # Send resume message
      spawn { send(ResumeMsg.new) }
    end

    # Initialize terminal (called at program start)
    def init_terminal : Exception?
      return if @disable_renderer
      init_input
    end

    # Restore terminal to original state
    def restore_terminal_state : Exception?
      # Flush queued commands; a write failure is reported from Run.
      keep_write_err(flush)

      # Restore input
      if err = restore_input
        return err
      end

      # Hard-reset terminal modes on real TTYs to avoid mode leakage when
      # shutdown ordering races with renderer/input teardown.
      if (tty_out = @tty_output) && tty_out.tty?
        begin
          tty_out << Ansi::ResetModifyOtherKeys
          tty_out << Ansi.kitty_keyboard(0, 1)
          tty_out << Ansi::ResetModeBracketedPaste
          tty_out << Ansi::ResetModeFocusEvent
          tty_out << Ansi::ResetModeMouseButtonEvent
          tty_out << Ansi::ResetModeMouseAnyEvent
          tty_out << Ansi::ResetModeMouseExtSgr
          tty_out << Ansi::ResetModeAltScreenSaveCursor
          tty_out << Ansi::SetModeTextCursorEnable
          tty_out << Ansi::ResetModeSynchronizedOutput
          tty_out << Ansi::ResetModeUnicodeCore
          tty_out.flush
        rescue ex
          return ex
        end
      end

      nil
    end

    # Restore TTY input to original state
    def restore_input : Exception?
      if stop = @reader_stop
        stop.close rescue nil
        @reader_stop = nil
      end

      shutdown_input
      @input_scanner = nil

      begin
        @console.try(&.restore)
      rescue ex
        return ex
      end

      nil
    end

    # shutdown_input cancels input before closing the reader's resources. It
    # keeps the bounded wait for slow readers, but retains ownership of a reader
    # that is still in use until its input loop has actually finished.
    private def shutdown_input
      reader = @cancel_reader
      return unless reader

      # The reader is closed below, or later once its input loop finishes.
      # Forget it so that a later run doesn't close it again: closing it closes
      # raw file descriptors, and closing one twice can close an unrelated file
      # that has since reused the number.
      @cancel_reader = nil

      if reader.cancel && (done = @read_loop_done)
        finished = false
        select
        when done.receive?
          finished = true
        when timeout(INPUT_READ_LOOP_TIMEOUT)
        end

        unless finished
          # The loop is still using the reader: keep ownership until it exits
          # rather than closing the reader from under it.
          spawn do
            done.receive?
            reader.close rescue nil
          end
          return
        end
      end

      reader.close rescue nil
    end

    # (Re)start input reading
    def init_input_reader(cancel : Bool = false) : Exception?
      if cancel && (reader = @cancel_reader)
        reader.cancel
        wait_for_read_loop
      end

      # Close the reader we are about to replace, otherwise its resources (e.g.
      # the epoll file descriptor on Linux) leak on every ReleaseTerminal and
      # RestoreTerminal cycle. Only close it once its read loop has exited: if
      # wait_for_read_loop timed out, the loop may still be using it.
      if (previous = @cancel_reader) && (done = @read_loop_done)
        loop_finished = false
        select
        when done.receive?
          loop_finished = true
        else
        end
        begin
          previous.close if loop_finished
        rescue ex
          return ex
        ensure
          @cancel_reader = nil
        end
      end

      term_type = @env.getenv("TERM")

      # Initialize cancelable reader
      if input = @input
        @cancel_reader = Ultraviolet::CancelReader.new(input)
      end

      # Initialize terminal reader
      if cancel_reader = @cancel_reader
        @input_scanner = Ultraviolet::TerminalReader.new(cancel_reader, term_type)
        @input_scanner.try(&.logger = @logger)
        STDERR.puts("tea: input scanner initialized term=#{term_type.inspect}") if ENV["TEA_DEBUG_IO"]?
      end

      @read_loop_done = Channel(Nil).new(1)
      @reader_stop = Channel(Nil).new(1)

      # Start read loop in background, passing the state it needs as arguments:
      # the loop can outlive shutdown, see #shutdown_input.
      done = @read_loop_done.as(Channel(Nil))
      scanner = @input_scanner
      errs = @errs
      spawn { read_loop(done, scanner, errs) }

      nil
    end

    # Read loop for input events
    #
    # It takes the per-run state it uses as arguments rather than reading it
    # from the instance: the loop can outlive #shutdown (see #shutdown_input) and
    # must not race with a later run replacing those fields.
    private def read_loop(done : Channel(Nil), scanner : Ultraviolet::TerminalReader?, errs : Channel(Exception))
      if scanner
        stream_input_events(scanner, errs)
      end
    rescue ex
      debug_input("tea: read_loop error #{ex.class}: #{ex.message}")
      report_read_loop_error(ex, errs)
    ensure
      debug_input("tea: read_loop end")
      # Close rather than send, so every later check sees the loop exited.
      done.close rescue nil
    end

    # Forward terminal events to the program until it stops.
    private def stream_input_events(scanner : Ultraviolet::TerminalReader, errs : Channel(Exception))
      eventc = Channel(Ultraviolet::Event).new
      stop = @reader_stop
      debug_input("tea: read_loop start")

      spawn { stream_events(scanner, eventc, stop, errs) }

      while @running
        event = eventc.receive?
        break unless event
        debug_input("tea: event #{event.class}")
        send(translate_input_event(event))
      end
    end

    # Pump events from the terminal reader into the event channel.
    private def stream_events(scanner : Ultraviolet::TerminalReader,
                              eventc : Channel(Ultraviolet::Event),
                              stop : Channel(Nil)?,
                              errs : Channel(Exception))
      scanner.stream_events(eventc, stop)
    rescue ex
      debug_input("tea: stream_events error #{ex.class}: #{ex.message}")
      report_read_loop_error(ex, errs)
    ensure
      debug_input("tea: stream_events finished")
      eventc.close
    end

    private def report_read_loop_error(ex : Exception, errs : Channel(Exception))
      if @running && !@shutdown_done
        errs.send(ex) rescue nil
      end
    end

    private def debug_input(message : String)
      STDERR.puts(message) if ENV["TEA_DEBUG_IO"]?
    end

    # drain_query_replies reads the replies to terminal queries that may still
    # be in flight after the input reader has stopped, and returns them.
    # Otherwise they stay in the tty input queue for the next reader: a process
    # started with ExecProcess, or the shell once the program exits (#1590).
    #
    # It sends a Primary Device Attributes (DA1) request and reads input until
    # the terminal answers it. Terminals answer requests in order, so by then
    # every earlier reply has been read. Nothing is drained when the last query
    # was sent long enough ago for its reply to have been read already.
    #
    # Divergences:
    # - ultraviolet's `Event` union has no `PrimaryDeviceAttributesEvent` (the
    #   scanner produces `Array(Int32)` and the channel cast raises), so the DA1
    #   answer is matched in the raw bytes and the replies before it are then
    #   parsed by a reader over that buffer. See shards_issues/ultraviolet.2.md.
    # - Go cancels the drain through the program context; this port relies on
    #   the bounded timeout, because ExecutionContext carries one cancel
    #   listener and the program already owns it.
    def drain_query_replies(ctx : ExecutionContext?) : Array(Msg)
      last = take_last_query
      return [] of Msg unless last
      return [] of Msg if Time.utc - last > QUERY_REPLY_WINDOW
      return [] of Msg if ctx.try(&.cancelled?)
      input = @input
      return [] of Msg if @tty_input.nil? || @tty_output.nil? || input.nil?

      # Make sure the pending queries themselves have been written, followed by
      # the DA1 request that marks the end of their replies.
      execute(Ansi::RequestPrimaryDeviceAttributes)
      if err = flush
        keep_write_err(err)
        return [] of Msg
      end

      replies = read_until_da1(input)
      # Everything before the DA1 answer is a reply to one of our queries.
      return [] of Msg if replies.empty?

      parse_events(replies)
    end

    # read_until_da1 reads from +input+ until the terminal answers the DA1
    # request, the drain times out, or reading fails. It returns the bytes that
    # arrived before the DA1 answer.
    private def read_until_da1(input : IO) : Bytes
      reader = Ultraviolet::CancelReader.new(input)
      finished = Channel(Nil).new(1)
      buffer = IO::Memory.new
      begin
        spawn do
          select
          when timeout(QUERY_DRAIN_TIMEOUT)
            reader.cancel
          when finished.receive
          end
        end

        chunk = Bytes.new(256)
        loop do
          count = begin
            reader.read(chunk)
          rescue Ultraviolet::CancelError
            break
          end
          break if count <= 0

          buffer.write(chunk[0, count])
          break if da1_reply_start(buffer.to_slice)
        end
      rescue IO::Error
        # A closed or failed reader ends the drain with what has arrived.
      ensure
        finished.send(nil) rescue nil
        reader.close rescue nil
      end

      data = buffer.to_slice
      if start = da1_reply_start(data)
        data[0, start]
      else
        data
      end
    end

    # da1_reply_start returns the offset of the Primary Device Attributes reply
    # (`CSI ? params c`) in +bytes+, or nil while it has not arrived in full.
    private def da1_reply_start(bytes : Bytes) : Int32?
      text = String.new(bytes)
      search = 0
      while start = text.index("\e[?", search)
        index = start + 3
        while index < text.size && (text[index].ascii_number? || text[index] == ';')
          index += 1
        end
        return start if index < text.size && text[index] == 'c' && index > start + 3

        search = start + 1
      end
      nil
    end

    # parse_events turns the bytes of terminal replies into program messages.
    private def parse_events(bytes : Bytes) : Array(Msg)
      driver = Ultraviolet::TerminalReader.new(IO::Memory.new(bytes), @env.getenv("TERM"))
      driver.logger = @logger

      eventc = Channel(Ultraviolet::Event).new
      spawn do
        driver.stream_events(eventc, nil)
      rescue
        # A malformed reply ends what can be parsed.
      ensure
        eventc.close rescue nil
      end

      events = [] of Msg
      while event = eventc.receive?
        events << translate_input_event(event)
      end
      events
    end

    # Wait for read loop to finish
    private def wait_for_read_loop
      if done = @read_loop_done
        select
        when done.receive?
          # Loop finished (the channel is closed once the loop exits)
        when timeout(INPUT_READ_LOOP_TIMEOUT)
          # Timeout - loop may be hanging
        end
      end
    end

    # fallback_dimensions returns width and height, falling back to COLUMNS and
    # LINES environment variables or 80x24 defaults when dimensions are
    # non-positive.
    def fallback_dimensions(width : Int32, height : Int32) : {Int32, Int32}
      width = positive_dimension(env_value("COLUMNS"), 80) if width <= 0
      height = positive_dimension(env_value("LINES"), 24) if height <= 0
      {width, height}
    end

    private def env_value(key : String) : String
      # Upstream behavior: an explicit program environment (even one without
      # the key) wins over the process environment.
      if @env.items.empty?
        ENV[key]? || ""
      else
        @env.getenv(key)
      end
    end

    private def positive_dimension(value : String, default : Int32) : Int32
      parsed = value.to_i?
      parsed && parsed > 0 ? parsed : default
    end

    # Check and report terminal resize
    def check_resize
      if tty_output = @tty_output
        ws = uninitialized LibC::Winsize
        if LibC.ioctl(tty_output.fd, Ultraviolet::TIOCGWINSZ, pointerof(ws).as(Void*)) == 0
          width, height = fallback_dimensions(ws.ws_col.to_i, ws.ws_row.to_i)
          @width, @height = width, height
          spawn { send(WindowSizeMsg.new(width, height)) }
          return
        end
      elsif @width > 0 && @height > 0
        # Non-TTY outputs (e.g. IO::Memory parity harnesses) still need an
        # initial size event when WithWindowSize has been configured.
        spawn { send(WindowSizeMsg.new(@width, @height)) }
        return
      end
    end

    # Initialize TTY input (set raw mode, etc.)
    # Platform-specific implementation
    def init_input : Exception?
      @tty_input = tty_device(@input)
      @tty_output = tty_device(@output)

      input_is_tty = @tty_input.try(&.tty?) || false
      _output_is_tty = @tty_output.try(&.tty?) || false
      if ENV["TEA_DEBUG_IO"]?
        STDERR.puts("tea: init_input input_tty=#{input_is_tty} output_tty=#{_output_is_tty} input=#{@input.class} output=#{@output.try(&.class)}")
      end

      # Go parity: raw mode is initialized based on input terminal capability.
      # Output TTY status is tracked independently for resize handling/queries.
      if input_is_tty
        begin
          @console = Ultraviolet::Console.new(@input, @output, @env.items)
          state = @console.try(&.make_raw)
          check_optimized_movements(state)
        rescue ex
          return ex
        end
      end

      nil
    end

    # Return the descriptor when +io+ is a terminal, nil otherwise.
    private def tty_device(io : IO?) : IO::FileDescriptor?
      return nil unless io

      fd = io.as?(IO::FileDescriptor)
      fd if fd && fd.tty?
    end

    private def check_optimized_movements(state : Ultraviolet::TtyState?) : Nil
      return unless state

      {% if flag?(:win32) %}
        @use_hard_tabs = true
        @use_backspace = true
      {% elsif flag?(:darwin) || flag?(:linux) || flag?(:solaris) || flag?(:aix) %}
        @use_hard_tabs = Ultraviolet.supports_hard_tabs(state.c_oflag.to_u64)
        @use_backspace = Ultraviolet.supports_backspace(state.c_lflag.to_u64)
      {% elsif flag?(:dragonfly) || flag?(:freebsd) %}
        @use_hard_tabs = Ultraviolet.supports_hard_tabs(state.c_oflag.to_u64)
      {% else %}
      {% end %}
    end

    # Suspend the process (Unix-specific)
    # Uses SIGTSTP/SIGCONT signals
    private def suspend_process
      {% if flag?(:unix) %}
        cont_channel = Channel(Nil).new(1)

        Signal::CONT.trap do
          cont_channel.send(nil) rescue nil
        end

        begin
          Process.signal(Signal::TSTP, 0)
          cont_channel.receive
        ensure
          Signal::CONT.reset
        end
      {% end %}
    end

    # Listen for window resize events (SIGWINCH on Unix)
    def listen_for_resize(done : Channel(Nil))
      {% if flag?(:unix) %}
        # Set up SIGWINCH handler
        Signal::WINCH.trap do
          check_resize
        end

        # Wait for done signal
        done.receive

        # Reset handler
        Signal::WINCH.reset
      {% else %}
        # Windows doesn't support SIGWINCH
        done.receive
      {% end %}
    end
  end

  # Suspend returns a command that suspends the program
  def self.suspend : Cmd
    -> : Msg? { SuspendMsg.new }
  end
end

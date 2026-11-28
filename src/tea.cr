# Port of github.com/charmbracelet/bubbletea v2-exp branch
# Package tea provides a framework for building rich terminal user interfaces
#
# This version ports the v2-exp branch which uses ultraviolet as the core event system.

require "time"
require "json"
require "base64"
require "colorful"
require "lipgloss"
{% if flag?(:perf_tools) %}
  require "perf_tools/fiber_trace"
{% end %}

module Tea
  # Version
  {% unless @type.has_constant?("VERSION") %}
    VERSION = "2.1.2"
  {% end %}

  # Errors
  class ProgramPanicError < Exception; end

  class ProgramKilledError < Exception; end

  class InterruptedError < Exception; end

  # Base Msg module - all message types include this
  module Msg
  end

  # In Go v2-exp: type Msg = uv.Event
  # Note: Ultraviolet::Event is used for input events, Tea::Msg for program messages

  # Value wraps any value to make it act as a Msg.
  # This allows primitive types like String, Int32 to be used as messages.
  struct Value(T)
    include Msg

    getter value : T

    def initialize(@value : T)
    end

    def ==(other : self)
      @value == other.value
    end

    def to_s(io)
      io << "Value(#{@value})"
    end
  end

  # Wrap any value as a Msg.
  # If the value is already a Msg, return it directly.
  # Otherwise, wrap it in Value.
  def self.wrap(value : T) : Msg forall T
    if value.is_a?(Msg)
      value
    else
      Value.new(value)
    end
  end

  # Shorthand for wrap - allows Tea[value] syntax
  def self.[](value : T) : Msg forall T
    wrap(value)
  end

  # Cmd is a function that returns a Msg (or nil).
  # In Go v2-exp: type Cmd func() Msg
  alias Cmd = Proc(Msg?)

  # Model contains the program's state as well as its core functions.
  # This is the interface that user models must implement.
  module Model
    abstract def init : Cmd?
    # Update may return:
    # - {Model, Cmd?} (native command flow)
    # - {Model, Msg?} (Go-style convenience; message is wrapped as a Cmd)
    # - Model (state change only; no command)
    abstract def update(msg : Msg)
    abstract def view : View
  end

  # View represents a terminal view that can be composed of multiple layers.
  # In v2-exp, View is a struct with many optional fields.
  struct View
    # Content is the screen content as styled strings with ANSI escape codes
    property content : String = ""

    # OnMouse is an optional mouse message handler
    property on_mouse : Proc(MouseMsg, Cmd?)? = nil

    # Cursor represents cursor position, style, and visibility
    property cursor : Cursor? = nil

    # BackgroundColor sets terminal background color
    property background_color : Colorful::Color? = nil

    # ForegroundColor sets terminal foreground color
    property foreground_color : Colorful::Color? = nil

    # WindowTitle sets the terminal window title
    property window_title : String = ""

    # ProgressBar shows a progress bar in the terminal
    property progress_bar : ProgressBar? = nil

    # ProgramStatus reports the program status to the terminal using the
    # Program Status Protocol (OSC 7501). The status is not cleared when the
    # program exits, so done and error reports stay visible to the user.
    property program_status : ProgramStatus? = nil

    # ProgramResume, when not nil, tells the terminal how to resume the program
    # after the terminal restarts, using the Program Resume Protocol (OSC
    # 7577). Support depends on the terminal: one that supports it sets the
    # `OSC7577_TOKEN` environment variable (see `EnvMsg`), and nothing is
    # reported without it. Resuming is a hint the terminal may ignore.
    #
    # Changing it sends a new report, and setting it back to nil, or to a
    # command that can't be reported, clears the record. It is reported again
    # when the program gets the terminal back after a suspend or Exec. While it
    # is set, programs started with ExecProcess don't inherit the token, so
    # they can't take the program's place.
    #
    # It is not cleared when the program exits, because a program that exits as
    # the terminal closes must keep it. When the user quits, leave it nil in
    # the last view so the terminal doesn't bring the program back.
    property program_resume : ProgramResume? = nil

    # AltScreen puts the program in the alternate screen buffer
    property? alt_screen : Bool = false

    # ReportFocus enables focus/blur message reporting
    property? report_focus : Bool = false

    # DisableBracketedPasteMode disables bracketed paste
    property? disable_bracketed_paste : Bool = false

    # MouseMode sets the mouse handling mode
    property mouse_mode : MouseMode = MouseMode::None

    # KeyboardEnhancements requests keyboard enhancement features
    property keyboard_enhancements : KeyboardEnhancements = KeyboardEnhancements.new

    def initialize(@content = "")
    end

    # Create a new view with the given content
    def self.new(content : String)
      view = View.allocate
      view.content = content
      view
    end

    # Go parity helper for View.SetContent().
    # ameba:disable Naming/AccessorMethodName
    def set_content(content : String) : self
      @content = content
      self
    end
    # ameba:enable Naming/AccessorMethodName
  end

  # ProgressBarState represents the state of the terminal progress bar.
  enum ProgressBarState
    None
    Default
    Error
    Indeterminate
    Warning

    # Go parity helper for ProgressBarState.String().
    # Values outside the known range return "Unknown" instead of panicking.
    def string : String
      case self
      when None          then "None"
      when Default       then "Default"
      when Error         then "Error"
      when Indeterminate then "Indeterminate"
      when Warning       then "Warning"
      else                    "Unknown"
      end
    end
  end

  # Go parity constants for ProgressBarState values.
  ProgressBarNone          = ProgressBarState::None
  ProgressBarDefault       = ProgressBarState::Default
  ProgressBarError         = ProgressBarState::Error
  ProgressBarIndeterminate = ProgressBarState::Indeterminate
  ProgressBarWarning       = ProgressBarState::Warning

  # ProgressBar represents a terminal progress bar.
  struct ProgressBar
    property state : ProgressBarState = ProgressBarState::None
    property value : Float64 = 0.0
    property max : Float64 = 100.0
    property label : String = ""

    def initialize(@state = ProgressBarState::None, @value = 0.0, @max = 100.0, @label = "")
      unless @state.in?({ProgressBarState::None, ProgressBarState::Indeterminate})
        @value = @value.clamp(0.0, 100.0)
      end
    end

    # Backward-compatible initializer used by older specs/examples.
    def initialize(@value : Float64, @max : Float64 = 100.0, @label : String = "")
      @state = ProgressBarState::Default
    end

    def percent
      (@value / @max * 100).clamp(0.0, 100.0)
    end
  end

  # MouseMode defines how mouse events are handled
  enum MouseMode
    None
    CellMotion
    AllMotion
  end

  # Go parity constants for MouseMode values.
  MouseModeNone       = MouseMode::None
  MouseModeCellMotion = MouseMode::CellMotion
  MouseModeAllMotion  = MouseMode::AllMotion

  # KeyboardEnhancements describes requested keyboard features
  struct KeyboardEnhancements
    # ReportEventTypes requests key repeat and release events
    property? report_event_types : Bool = false

    # ReportAlternateKeys requests reporting of alternate key representations
    property? report_alternate_keys : Bool = false

    # ReportAllKeys requests reporting of all keys including non-ASCII
    property? report_all_keys : Bool = false

    # ReportAssociatedText requests reporting of associated text
    property? report_associated_text : Bool = false

    def initialize(
      @report_event_types = false,
      @report_alternate_keys = false,
      @report_all_keys = false,
      @report_associated_text = false,
    )
    end
  end

  # Cursor represents the cursor position, style, and visibility
  struct Cursor
    property x : Int32 = 0
    property y : Int32 = 0
    property? visible : Bool = true
    property style : CursorStyle = CursorStyle::Block
    property color : Colorful::Color? = nil

    def initialize(
      @x = 0,
      @y = 0,
      @visible = true,
      @style = CursorStyle::Block,
      @color = nil,
    )
    end

    def position
      {x, y}
    end
  end

  # Go parity helper for NewView().
  def self.new_view(content : String = "") : View
    View.new(content)
  end

  # Go parity helper for NewCursor().
  def self.new_cursor(
    x : Int32 = 0,
    y : Int32 = 0,
    visible : Bool = true,
    style : CursorStyle = CursorStyle::Block,
    color : Colorful::Color? = nil,
  ) : Cursor
    Cursor.new(x, y, visible, style, color)
  end

  # Go parity helper for NewProgressBar().
  def self.new_progress_bar(
    state : ProgressBarState = ProgressBarState::None,
    value : Float64 = 0.0,
    max : Float64 = 100.0,
    label : String = "",
  ) : ProgressBar
    ProgressBar.new(state, value, max, label)
  end

  # CursorStyle defines the cursor appearance
  enum CursorStyle
    Block
    BlockBlinking
    Underline
    UnderlineBlinking
    Bar
    BarBlinking
  end

  # Go parity alias from cursor.go
  alias CursorShape = CursorStyle
  CursorBlock     = CursorShape::Block
  CursorUnderline = CursorShape::Underline
  CursorBar       = CursorShape::Bar

  # Position represents a 2D position
  struct Position
    property x : Int32
    property y : Int32

    def initialize(@x : Int32, @y : Int32)
    end
  end

  # Program is a terminal user interface
  class Program
    # Configuration options
    property fps : Int32 = 60
    property initial_model : Model? = nil
    property? disable_input : Bool = false
    property? disable_signal_handler : Bool = false
    property? disable_catch_panics : Bool = false
    property? disable_renderer : Bool = false
    property filter : Proc(Model, Msg, Msg?)? = nil
    property external_context : ExecutionContext? = nil

    # Terminal dimensions
    property width : Int32 = 0
    property height : Int32 = 0
    property? startup_alt_screen : Bool = false
    property startup_mouse_mode : MouseMode? = nil
    property? startup_report_focus : Bool = false
    property? startup_bracketed_paste : Bool = false

    # Internal state
    property? ignore_signals : Bool = false
    @use_hard_tabs : Bool = false
    @use_backspace : Bool = false
    @running : Bool = false
    @quitting : Bool = false
    @killed : Bool = false
    @interrupted : Bool = false
    @msgs = Channel(Msg).new(1000) # Large buffer for high message volume
    @cmds = Channel(Cmd).new(1000) # Large buffer for high command volume
    @errs = Channel(Exception).new(1)
    # First error writing to the output; guarded by @write_err_mutex. Reported
    # from #run once the terminal is restored.
    @write_err : Exception? = nil
    @write_err_mutex = Mutex.new
    # When a terminal query was last written, or nil once its reply has been
    # read. See #drain_query_replies.
    @last_query : Time? = nil
    @last_query_mutex = Mutex.new
    @finished = Channel(Nil).new
    @mutex = Mutex.new
    @shutdown_mutex = Mutex.new
    @shutdown_done = false
    @signals_installed : Bool = false

    # Output handling
    property output : IO? = nil
    @output_buf = IO::Memory.new

    # Input handling
    property input : IO? = nil

    # Environment
    property env : Ultraviolet::Environ = Ultraviolet::Environ.new([] of String)

    # Color profile override (nil = auto-detect from renderer/terminal)
    property profile : Ultraviolet::ColorProfile? = nil

    # The renderer. Go keeps this unexported and its own tests set it to
    # instrument the frame ticker; the setter exists for the same reason.
    property renderer : Renderer? = nil
    # Program diagnostics. TEA_TRACE points it at a file for the duration of
    # a run; Go's own tests inspect it, so the getter is public.
    getter logger : Ultraviolet::Logger? = nil
    @renderer_done : Channel(Nil)? = nil
    @renderer_exited : Channel(Nil)? = nil

    # Wakes the renderer when it has stopped ticking because nothing was
    # changing. See #start_renderer.
    @renderer_wake = Channel(Nil).new(1)

    # Set when Run has started. `quit` is a no-op before this is set, so a
    # Quit issued while nothing is listening cannot swallow later work.
    @started : Bool = false

    # Whether Run has been called before, so its per-run state can be
    # reinitialized on subsequent runs.
    @ran_once : Bool = false

    # TEA_TRACE points at a file that receives program and renderer
    # diagnostics for the duration of a run.
    @trace_path : String? = nil

    def initialize(@initial_model : Model? = nil)
      trace_path = ENV["TEA_TRACE"]?
      @trace_path = trace_path if trace_path && !trace_path.empty?
    end

    # Start the program with the given context
    def run(context : ExecutionContext? = nil) : Tuple(Model?, Exception?)
      model = @initial_model
      return {nil, Exception.new("No initial model provided")} unless model
      run_context = context || @external_context || ExecutionContext.default
      cancel_signal = Channel(Nil).new(1)
      @finished = Channel(Nil).new
      @shutdown_done = false
      @started = false

      # When a previous run already tore down its per-run state, recreate it so
      # the Program can be run again. The first run keeps the channels created
      # in initialize: messages and commands may be sent before run (Go's Send
      # blocks on an unbuffered channel until the loop starts), and recreating
      # them here dropped everything queued — including a Kill issued before
      # the program started.
      if @ran_once
        @errs = Channel(Exception).new(1)
        @cmds = Channel(Cmd).new(1000)
        @write_err_mutex.synchronize { @write_err = nil }
      end
      @ran_once = true

      # Open the trace file for this run and close it when the run ends, so
      # each run leaks neither the file nor its descriptor.
      trace_file = nil
      if path = @trace_path
        begin
          trace_file = File.open(path, "a")
          @logger = FileLogger.new(trace_file, "bubbletea: ")
        rescue
          trace_file = nil
        end
      end

      run_context.on_cancel do
        spawn do
          cancel_signal.send(nil)
        rescue Channel::ClosedError
        end
      end

      # Files opened for input below. Nothing else owns them, so close them
      # when Run returns instead of leaking a /dev/tty descriptor per run.
      opened_tty : {IO, IO}? = nil

      begin
        @output ||= STDOUT
        if @disable_input
          @input = nil
        elsif @input.nil?
          @input = STDIN
          if stdin = @input
            unless stdin.tty?
              begin
                tty_in, tty_out = TTY.open
                @input = tty_in
                opened_tty = {tty_in, tty_out}
              rescue ex
                return {model, Exception.new("bubbletea: error opening TTY: #{ex.message}")}
              end
            end
          end
        end
        if @env.items.empty?
          @env = Ultraviolet::Environ.new(ENV.map { |k, v| "#{k}=#{v}" })
        end

        @running = true
        @started = true
        @quitting = false
        @interrupted = false
        @killed = false

        {% if flag?(:perf_tools) %}
          if ENV["TEA_PERF_SCHED"]? == "1"
            spawn do
              while @running
                sleep 2.seconds
                STDERR.puts("tea: perf fiber snapshot")
                PerfTools::FiberTrace.pretty_log_fibers(STDERR)
              end
            rescue ex
              STDERR.puts("tea: perf snapshot error #{ex.class}: #{ex.message}")
            end

            {% if flag?(:unix) %}
              Signal::USR1.trap do
                spawn do
                  STDERR.puts("tea: perf fiber snapshot (SIGUSR1)")
                  PerfTools::FiberTrace.pretty_log_fibers(STDERR)
                rescue ex
                  STDERR.puts("tea: perf snapshot error #{ex.class}: #{ex.message}")
                end
              end
            {% end %}
          end
        {% end %}

        start_signal_handler
        if err = init_terminal
          restore_terminal_state rescue nil
          return {model, err}
        end

        # Match Go startup ordering: initialize dimensions before renderer setup.
        width = @width
        height = @height
        if tty_output = @tty_output
          ws = uninitialized LibC::Winsize
          if LibC.ioctl(tty_output.fd, Ultraviolet::TIOCGWINSZ, pointerof(ws).as(Void*)) == 0
            width, height = fallback_dimensions(ws.ws_col.to_i, ws.ws_row.to_i)
          else
            width, height = fallback_dimensions(width, height)
          end
        end
        @width = width
        @height = height

        init_renderer
        resize_msg = WindowSizeMsg.new(@width, @height)
        spawn { send(resize_msg) }
        @renderer.try &.resize(@width, @height)
        spawn { send(EnvMsg.new(@env)) }
        if @input
          if err = init_input_reader
            # Input may already be in raw mode, so restore it before returning.
            restore_terminal_state rescue nil
            return {model, err}
          end
        end
        start_renderer

        # Match Go behavior: query synchronized output support by default.
        # Allow explicit opt-out for problematic terminals.
        if !@disable_renderer && should_query_synchronized_output(@env)
          execute_query(Ansi::RequestModeSynchronizedOutput + Ansi::RequestModeUnicodeCore)
        end

        # Start command processor
        _command_processor = spawn do
          while cmd = @cmds.receive?
            # Match Go: execute each command in its own fiber so long-running
            # commands don't block command intake and message delivery order.
            dispatch_cmd_async(cmd)
          end
        end

        # Initialize
        cmd = model.init
        if cmd
          # Go parity: route init commands through the command processor.
          send(cmd)
        end

        # Render initial view after startup side effects and init command dispatch.
        render(model)

        # Main event loop
        loop do
          if run_context.cancelled?
            @killed = true
            break
          end

          select
          when cancel_signal.receive
            @killed = true
            break
          when err = @errs.receive
            @killed = true
            shutdown(true)
            if err.is_a?(ProgramKilledError)
              return {model, err}
            end
            return {model, ProgramKilledError.new("program was killed", cause: err)}
          when msg = @msgs.receive
            break if @quitting

            # Ignore implausible terminal resize reports: a confused terminal
            # can report absurd dimensions, and honouring them allocates an
            # enormous screen buffer.
            if msg.is_a?(WindowSizeMsg) && !Tea.is_plausible_window_size(msg.width, msg.height)
              next
            end

            # Apply filter if set
            if filter = @filter
              msg = filter.call(model, msg)
              next unless msg
            end

            # Handle special messages
            case msg
            when QuitMsg
              @quitting = true
              break
            when InterruptMsg
              @quitting = true
              @interrupted = true
              break
            when SuspendMsg
              suspend if SUSPEND_SUPPORTED
            when BatchMsg
              spawn { exec_batch_msg(msg) }
              next
            when SequenceMsg
              spawn { exec_sequence_msg(msg) }
              next
            when MouseClickMsg, MouseReleaseMsg, MouseWheelMsg, MouseMotionMsg
              if renderer = @renderer
                if cmd = renderer.on_mouse(msg.as(MouseMsg))
                  send(cmd)
                end
              end
            when ReadClipboardMsg
              execute_query("\e]52;c;?\a")
            when SetClipboardMsg
              execute("\e]52;c;#{Base64.strict_encode(msg.content)}\a")
            when ReadPrimaryClipboardMsg
              execute_query("\e]52;p;?\a")
            when SetPrimaryClipboardMsg
              execute("\e]52;p;#{Base64.strict_encode(msg.content)}\a")
            when RequestBackgroundColorMsg
              execute_query("\e]11;?\a")
            when RequestForegroundColorMsg
              execute_query("\e]10;?\a")
            when RequestCursorColorMsg
              execute_query("\e]12;?\a")
            when RequestCursorPositionMsg
              execute_query(Ansi::RequestCursorPositionReport)
            when RequestProgramStatusSupportMsg
              execute_query(Ansi::RequestProgramStatusSupport)
            when TerminalVersionRequestMsg
              execute_query("\e[>q")
            when RequestCapabilityMsg
              execute_query("\eP+q#{msg.capability.to_slice.hexstring.upcase}\e\\")
            when CapabilityMsg
              if (msg.content == "RGB" || msg.content == "Tc") && @profile != Ultraviolet::ColorProfile::TrueColor
                profile = Ultraviolet::ColorProfile::TrueColor
                @profile = profile
                send(ColorProfileMsg.new(profile))
              end
            when ColorProfileMsg
              @profile = msg.profile
              @renderer.try &.set_color_profile(msg.profile)
            when ModeReportMsg
              if msg.mode == 2026 && msg.value != 0
                @renderer.try &.syncd_updates=(true)
              elsif msg.mode == 2027
                @renderer.try &.set_width_method(GRAPHEME_WIDTH_METHOD)
              end
            when WindowSizeMsg
              @renderer.try &.resize(msg.width, msg.height)
              @width = msg.width
              @height = msg.height
            when WindowSizeRequestMsg
              spawn { check_resize }
            when PrintLineMsg
              keep_write_err(@renderer.try(&.insert_above(msg.content)))
            when ExecMsg
              exec(msg.cmd, msg.callback)
            when RawMsg
              # Write raw message to output without formatting
              execute(msg.msg)
            when ClearScreenMsg
              @renderer.try &.clear_screen
            end

            # Update model for all non-terminal control flow messages.
            model, cmd = normalize_update_result(model.update(msg))
            send(cmd) if cmd
            render(model)
          end

          break if @quitting
        end

        @running = false
        # Go parity: perform one final render on graceful shutdown.
        render(model) unless @interrupted || @killed
        shutdown(false)
        if @interrupted
          {model, InterruptedError.new("program was interrupted")}
        elsif @killed
          {model, ProgramKilledError.new("program was killed")}
        else
          # A failure to write to the output surfaces here, after the terminal
          # has been restored.
          {model, first_write_err}
        end
      rescue ex
        @running = false
        @killed = true unless @disable_catch_panics
        shutdown(true)
        if @disable_catch_panics
          {model, ex}
        else
          panic = ProgramPanicError.new("program experienced a panic: #{ex.message}", cause: ex)
          {model, ProgramKilledError.new("program was killed", cause: panic)}
        end
      ensure
        @started = false
        # Traps stay installed through shutdown (see #start_signal_handler) and
        # are restored only now, after the terminal has been given back.
        stop_signal_handler
        cancel_signal.close rescue nil
        trace_file.try(&.close)
        if tty = opened_tty
          tty_in, tty_out = tty
          tty_in.close rescue nil
          tty_out.close rescue nil
        end
      end
    end

    # Send a command to be executed
    def send(cmd : Cmd?)
      return unless cmd
      return if @shutdown_done
      @cmds.send(cmd) rescue nil
    end

    # Normalize a model update return value into {Model, Cmd?}
    private def normalize_update_result(result) : Tuple(Model, Cmd?)
      case result
      when Model
        {result, nil}
      when Tuple
        unless result.size == 2
          raise Exception.new("Model#update tuple must have exactly 2 elements")
        end

        model = result[0]
        unless model.is_a?(Model)
          raise Exception.new("First element of Model#update tuple must implement Tea::Model")
        end

        {model, normalize_update_action(result[1])}
      else
        raise Exception.new("Model#update must return Model or Tuple(Model, Cmd?/Msg?)")
      end
    end

    # Accept either Cmd or Msg as the update action.
    # Returning Msg mirrors the Go ergonomics (e.g. Tea.quit).
    private def normalize_update_action(action) : Cmd?
      case action
      when Nil
        nil
      when Cmd
        action
      when Msg
        (->(captured : Msg) : Cmd { -> : Msg? { captured } }).call(action)
      else
        raise Exception.new("Second element of Model#update tuple must be Cmd, Msg, or nil")
      end
    end

    # Send a message to the program
    def send(msg : Msg)
      return if @shutdown_done
      @msgs.send(msg) rescue nil
    end

    # Execute a batch message (commands run concurrently)
    private def exec_batch_msg(msg : BatchMsg)
      commands = msg.commands
      return if commands.empty?

      done = Channel(Nil).new(commands.size)
      commands.each do |cmd|
        next unless cmd
        exec_batch_command_async(cmd, done)
      end
      # Wait for all commands to complete
      commands.size.times { done.receive }
    end

    # Execute a sequence message (commands run sequentially)
    private def exec_sequence_msg(msg : SequenceMsg)
      msg.commands.each do |cmd|
        next unless cmd
        begin
          result = cmd.call
          case result
          when BatchMsg
            exec_batch_msg(result)
          when SequenceMsg
            exec_sequence_msg(result)
          else
            send(result) if result
          end
        rescue ex
          handle_runtime_exception(ex)
        end
      end
    end

    private def dispatch_cmd_async(cmd : Cmd)
      spawn do
        msg = cmd.call
        send(msg) if msg
      rescue ex
        handle_runtime_exception(ex)
      end
    end

    private def exec_batch_command_async(cmd : Cmd, done : Channel(Nil))
      spawn do
        result = cmd.call
        case result
        when BatchMsg
          exec_batch_msg(result)
        when SequenceMsg
          exec_sequence_msg(result)
        else
          send(result) if result
        end
      rescue ex
        handle_runtime_exception(ex)
      ensure
        done.send(nil)
      end
    end

    # translate_input_event translates an ultraviolet event into a Bubble Tea message
    # Matches Go's translateInputEvent function
    # ameba:disable Metrics/CyclomaticComplexity
    def translate_input_event(event : Ultraviolet::Event) : Msg
      case event
      when Ultraviolet::ClipboardEvent
        ClipboardMsg.new(event.content)
      when Ultraviolet::ForegroundColorEvent
        ForegroundColorMsg.new(convert_uv_color(event.color))
      when Ultraviolet::BackgroundColorEvent
        BackgroundColorMsg.new(convert_uv_color(event.color))
      when Ultraviolet::CursorColorEvent
        CursorColorMsg.new(convert_uv_color(event.color))
      when Ultraviolet::CursorPositionEvent
        CursorPositionMsg.new(event.x, event.y)
      when Ultraviolet::FocusEvent
        FocusMsg.new
      when Ultraviolet::BlurEvent
        BlurMsg.new
      when Ultraviolet::Key
        # Key press event from ultraviolet
        convert_uv_key(event)
      when Ultraviolet::MouseClickEvent
        MouseClickMsg.new(convert_uv_mouse(event.mouse))
      when Ultraviolet::MouseMotionEvent
        MouseMotionMsg.new(convert_uv_mouse(event.mouse))
      when Ultraviolet::MouseReleaseEvent
        MouseReleaseMsg.new(convert_uv_mouse(event.mouse))
      when Ultraviolet::MouseWheelEvent
        MouseWheelMsg.new(convert_uv_mouse(event.mouse))
      when Ultraviolet::PasteEvent
        PasteMsg.new(event.content)
      when Ultraviolet::PasteStartEvent
        PasteStartMsg.new
      when Ultraviolet::PasteEndEvent
        PasteEndMsg.new
      when Ultraviolet::WindowSizeEvent
        WindowSizeMsg.new(event.width, event.height)
      when Ultraviolet::CapabilityEvent
        CapabilityMsg.new(event.content)
      when Ultraviolet::TerminalVersionEvent
        TerminalVersionMsg.new(event.name)
      when Ultraviolet::KeyboardEnhancementsEvent
        KeyboardEnhancementsMsg.new(convert_uv_enhancements(event))
      when Ultraviolet::ModeReportEvent
        ModeReportMsg.new(event.mode, event.value)
      when Ultraviolet::ProgramStatusSupportEvent
        ProgramStatusSupportMsg.new
      else
        Tea.wrap(event)
      end
    end

    # Convert ultraviolet Key to Tea Key
    private def convert_uv_key(uv_key : Ultraviolet::Key) : Key
      # Create Tea::Key directly from Ultraviolet::Key fields
      # This matches Go's conversion: KeyPressMsg(e) where e is uv.KeyPressEvent (alias for uv.Key)
      Key.new(
        text: uv_key.text,
        mod: convert_uv_modifiers(uv_key.mod),
        code: uv_key.code,
        shifted_code: uv_key.shifted_code,
        base_code: uv_key.base_code,
        is_repeat: uv_key.is_repeat?
      )
    end

    # Convert ultraviolet modifiers to Tea KeyMod
    private def convert_uv_modifiers(uv_mod : Ultraviolet::KeyMod) : KeyMod
      result = 0
      result |= Ultraviolet::ModShift if Tea::KeyModHelpers.shift?(uv_mod)
      result |= Ultraviolet::ModAlt if Tea::KeyModHelpers.alt?(uv_mod)
      result |= Ultraviolet::ModCtrl if Tea::KeyModHelpers.ctrl?(uv_mod)
      result |= Ultraviolet::ModMeta if Tea::KeyModHelpers.meta?(uv_mod)
      result |= Ultraviolet::ModSuper if Tea::KeyModHelpers.super?(uv_mod)
      result |= Ultraviolet::ModHyper if Tea::KeyModHelpers.hyper?(uv_mod)
      result
    end

    # Convert ultraviolet Mouse to Tea Mouse
    private def convert_uv_mouse(uv_mouse : Ultraviolet::Mouse) : Mouse
      # Tea::MouseButton is an alias of Ultraviolet::MouseButton, so the
      # upstream conversion is the identity function.
      Mouse.new(
        x: uv_mouse.x,
        y: uv_mouse.y,
        button: uv_mouse.button,
        modifiers: convert_uv_modifiers(uv_mouse.mod)
      )
    end

    # Convert ultraviolet KeyboardEnhancementsEvent to Tea KeyboardEnhancements
    private def convert_uv_enhancements(uv_event : Ultraviolet::KeyboardEnhancementsEvent) : KeyboardEnhancements
      enhancements = KeyboardEnhancements.new
      enhancements.report_event_types = uv_event.contains?(Ansi::KittyReportEventTypes)
      enhancements.report_alternate_keys = uv_event.contains?(Ansi::KittyReportAlternateKeys)
      enhancements.report_all_keys = uv_event.contains?(Ansi::KittyReportAllKeysAsEscapeCodes)
      enhancements.report_associated_text = uv_event.contains?(Ansi::KittyReportAssociatedKeys)
      enhancements
    end

    private def convert_uv_color(uv_color : Ultraviolet::Color) : Colorful::Color
      Colorful::Color.new(
        uv_color.r.to_f64 / 255.0,
        uv_color.g.to_f64 / 255.0,
        uv_color.b.to_f64 / 255.0
      )
    end

    # Quit the program
    #
    # Quit is a no-op before Run starts: nothing is listening yet, so queueing
    # the message would swallow the work the program is about to do.
    def quit
      return unless @started
      send(QuitMsg.new)
    end

    # Check if the program is running
    def running?
      @running
    end

    # Kill stops the program immediately and restores terminal state.
    #
    # A Kill issued while Run is still initializing must still stop the
    # program, so this does not check @running: the error waits in @errs (which
    # the first run keeps from initialize) until the event loop picks it up.
    def kill
      @killed = true
      @quitting = true
      select
      when @errs.send(ProgramKilledError.new("program was killed"))
      else
      end
    end

    # Wait blocks until the program finishes
    def wait
      @finished.receive?
    end

    # Println prints above the program. This output is unmanaged by the
    # program and will persist across renders by the program.
    #
    # If the alternate screen is active no output will be printed.
    # If the program has already exited this is a no-op.
    def println(*args)
      send(PrintLineMsg.new(args.map(&.to_s).join(" ")))
    end

    # Printf prints above the program. It takes a format template followed by
    # values similar to the fmt.Printf template. This output is unmanaged by
    # the program and will persist across renders by the program.
    #
    # If the alternate screen is active no output will be printed.
    # If the program has already exited this is a no-op.
    def printf(template : String, *args)
      send(PrintLineMsg.new(template % args))
    end

    # Execute writes an ANSI sequence to the output buffer
    def execute(sequence : String)
      @mutex.synchronize do
        @output_buf << sequence
      end
      wake_renderer
    end

    # ExecuteQuery writes a terminal query to the output buffer. Queries expect
    # a reply on input, so when input is disabled the query is skipped: the
    # program cannot read the response, and the terminal's reply would leak
    # into the shell once the program exits (#1590).
    #
    # This covers every query that expects a reply, including background,
    # foreground, and cursor color requests, cursor position reports,
    # clipboard reads, and terminal version and termcap queries.
    def execute_query(sequence : String)
      return if @disable_input

      note_query
      execute(sequence)
    end

    # note_query records that a terminal query is about to be written, so its
    # reply can be read before the terminal is handed back. See
    # #drain_query_replies.
    def note_query
      @last_query_mutex.synchronize { @last_query = Time.utc }
    end

    # take_last_query returns when a query was last written and forgets it, so a
    # later drain only acts on queries sent after this point.
    private def take_last_query : Time?
      @last_query_mutex.synchronize do
        last = @last_query
        @last_query = nil
        last
      end
    end

    # Flush writes the output buffer to the actual output
    # flush writes the program's queued output and returns the write error, if
    # any. The buffer is kept on failure so the error is the one reported and
    # nothing is silently dropped.
    def flush : Exception?
      @mutex.synchronize do
        if @output_buf.size > 0
          if output = @output
            output.write(@output_buf.to_slice)
            output.flush
          end
          @output_buf.clear
        end
        nil
      end
    rescue ex
      ex
    end

    # keep_write_err remembers +err+ as the error to return from #run if it is
    # the first error writing to the output. Later errors are dropped so they do
    # not hide the first one.
    private def keep_write_err(err : Exception?)
      return unless err

      @write_err_mutex.synchronize do
        @write_err ||= err
      end
    end

    # first_write_err returns the first error kept by #keep_write_err.
    private def first_write_err : Exception?
      @write_err_mutex.synchronize { @write_err }
    end

    # Shutdown performs cleanup and restores terminal state
    def shutdown(kill : Bool)
      should_shutdown = false
      @shutdown_mutex.synchronize do
        unless @shutdown_done
          @shutdown_done = true
          should_shutdown = true
        end
      end
      return unless should_shutdown

      @running = false
      shutdown_input
      @cmds.close rescue nil
      stop_renderer(kill)
      # Read the replies to queries that are still in flight, so they don't end
      # up in the shell as typed input once the program exits. The program is
      # shutting down, so the drain only has its own timeout.
      drain_query_replies(nil)
      restore_terminal_state rescue nil
      @finished.close rescue nil
    end

    # exec runs an ExecCommand and delivers results to the program
    # Matches Go's exec method logic exactly
    def exec(cmd : ExecCommand, callback : ExecCallback?)
      # Blank the current view before releasing the terminal so the renderer's
      # final flush doesn't write the last View() output to stdout, where it
      # would persist after the subprocess exits. Terminal mode flags such as
      # AltScreen are preserved so the screen mode is restored on resume.
      # See issue #431.
      @renderer.try &.clear_view

      if err = release_terminal(false)
        # If we can't release input, abort
        if callback
          spawn { send(callback.call(err)) }
        end
        return
      end

      # A program that resumes itself brings back what it started, so the child
      # must not be resumed in its place.
      strip_resume_token(cmd)

      # Set up command I/O - these are method calls, not assignments
      if input = @input
        cmd.set_stdin(input)
      end
      if output = @output
        cmd.set_stdout(output)
        cmd.set_stderr(output)
      end

      # Execute system command
      begin
        cmd.run
      rescue ex
        # If run fails, try to restore terminal and send error
        restore_terminal rescue nil
        if callback
          spawn { send(callback.call(ex)) }
        end
        return
      end

      # Have the program re-capture input
      err = restore_terminal
      if callback
        spawn { send(callback.call(err)) }
      end
    end

    # strip_resume_token removes the Program Resume token from an OS command's
    # environment while the program reports a resume command, so a child started
    # with Exec cannot take the program's place.
    private def strip_resume_token(cmd : ExecCommand)
      command = cmd.as?(OSExecCommand)
      renderer = @renderer
      return unless command && renderer && renderer.reports_program_resume?

      env = command.env || ENV.to_h
      env.delete(Ansi::ProgramResumeTokenEnv)
      command.env = env
    end

    # releaseTerminal releases terminal control for external commands
    def release_terminal(reset : Bool) : Exception?
      @ignore_signals = true

      # Wait for the read loop only when there is a reader to cancel: without
      # input the wait would still run its full timeout on every release.
      if reader = @cancel_reader
        reader.cancel
        wait_for_read_loop
      end

      if renderer = @renderer
        stop_renderer(false)
        renderer.reset if reset
      end

      keep_write_err(flush) if reset

      # Replies to queries we sent may still be in flight. Read them now, while
      # the terminal is still in raw mode, so they don't end up as input for
      # whoever gets the terminal next, e.g. an exec'd process. The program gets
      # them once its event loop resumes.
      events = drain_query_replies(nil)
      unless events.empty?
        spawn { events.each { |event| send(event) } }
      end

      restore_input
    end

    # restore_terminal restores terminal control after external commands
    def restore_terminal : Exception?
      if err = init_terminal
        return err
      end

      err = init_input
      return err if err

      if @input
        err = init_input_reader(true)
        return err if err
      end

      start_renderer
      spawn { check_resize }

      nil
    end

    # render renders the current model view
    private def render(model : Model)
      if renderer = @renderer
        view = model.view
        view.alt_screen = true if @startup_alt_screen
        if mode = @startup_mouse_mode
          view.mouse_mode = mode if view.mouse_mode == MouseMode::None
        end
        view.report_focus = true if @startup_report_focus
        view.disable_bracketed_paste = false if @startup_bracketed_paste
        renderer.render(view)
        wake_renderer
      end
    end

    # wake_renderer restarts the renderer's ticker if it was stopped because
    # nothing was changing. It never blocks.
    private def wake_renderer
      select
      when @renderer_wake.send(nil)
      else
      end
    end

    private def init_renderer
      # Go only builds a renderer when none is set, so a caller (or a test) can
      # supply its own before Run.
      if @renderer.nil?
        if @disable_renderer
          @renderer = NilRenderer.new
        else
          width = @width > 0 ? @width : 80
          height = @height > 0 ? @height : 24
          output = @output || STDOUT
          cursed = CursedRenderer.new(output, @env, width, height)
          if logger = @logger
            cursed.set_logger(logger)
          end
          # Go parity: set cursor movement optimizations from termios support.
          cursed.set_optimizations(@use_hard_tabs, @use_backspace, {% if flag?(:unix) %} @tty_input.nil? {% else %} false {% end %})
          # With input disabled, keyboard enhancement queries would leak their
          # terminal responses after the program exits.
          cursed.no_input = @disable_input
          # Queries the renderer writes are recorded so their replies can be
          # drained before the terminal is handed back.
          cursed.on_query = -> { note_query }
          @renderer = cursed
        end
      end
      if @profile.nil?
        output = @output || STDOUT
        @profile = Ultraviolet::ColorProfile.detect(output, @env.items)
      end

      if profile = @profile
        @renderer.try &.set_color_profile(profile)
        spawn { send(ColorProfileMsg.new(profile)) }
      end
    end

    private def start_renderer
      renderer = @renderer
      return unless renderer

      done = Channel(Nil).new(1)
      @renderer_done = done
      # Go's stopRenderer blocks until the renderer goroutine has taken the
      # `rendererDone` send (tea.go:1536), so a tick in flight can never flush a
      # frame or queued output after `renderer.close` has written the epilogue.
      # Our send is buffered, so it pairs with this exit signal instead.
      exited = Channel(Nil).new(1)
      @renderer_exited = exited

      renderer.start

      spawn do
        render_loop(renderer, done)
      ensure
        exited.send(nil) rescue nil
      end
    end

    # render_loop draws frames until +done+ receives or the renderer raises.
    #
    # Go uses time.NewTicker, which keeps a fixed schedule: work done in a tick
    # does not push the next tick back, and missed ticks are dropped rather than
    # replayed. A plain `timeout(interval)` loop drifts by the work time, which
    # changed the number of repaints an example emits. Each run of the renderer
    # gets its own deadline, so a fiber that is still exiting cannot reschedule
    # the next one.
    private def render_loop(renderer : Renderer, done : Channel(Nil)) : Nil
      interval = (1.0 / @fps).seconds
      # Stop ticking after about half a second of frames with nothing to draw.
      idle_frames = {@fps // 2, 1}.max
      next_flush = Time.instant + interval
      idle = 0       # consecutive frames with nothing to draw
      parked = false # whether the ticker is stopped
      last = Time.instant

      loop do
        if parked
          # Nothing is changing: sleep until something wakes us.
          select
          when done.receive
            return
          when @renderer_wake.receive
            # Resume on the same frame boundaries as if the ticker had never
            # stopped, so frames are drawn exactly when they would have been.
            parked = false
            next_flush = next_tick_after(last, interval)
          end
        else
          now = Time.instant
          wait = next_flush - now
          wait = 0.seconds if wait.negative?

          select
          when done.receive
            return
          when @renderer_wake.receive
            # Already ticking; the next frame will pick the work up.
            next
          when timeout(wait)
            last = next_flush

            if (drew = flush_frame(renderer)).nil?
              # The renderer raised and the program is shutting down. Stop
              # drawing; the caller reports this fiber's exit.
              return
            end

            # Nothing is changing for long enough: stop waking up every frame
            # until there is something to draw, see #wake_renderer.
            idle = drew ? 0 : idle + 1
            parked = true if idle >= idle_frames

            next_flush += interval
            now = Time.instant
            if next_flush <= now
              # Behind schedule: reschedule from now and drop the missed ticks,
              # as Go's ticker does.
              next_flush = now + interval
            end
          end
        end
      end
    end

    # flush_frame writes the program's queued output and the renderer's pending
    # frame, and reports whether a frame was drawn.
    #
    # It returns nil when the renderer raised, in which case the program is
    # already shutting down: shutdown runs on another fiber because it waits for
    # this one to exit (see #stop_renderer), and this fiber can only exit once
    # the tick returns.
    private def flush_frame(renderer : Renderer) : Bool?
      keep_write_err(flush)
      drew, err = renderer.flush(false)
      keep_write_err(err)
      drew
    rescue ex
      raise ex if @disable_catch_panics

      spawn handle_runtime_exception(ex)
      nil
    end

    # next_tick_after returns the first frame boundary after now, given that the
    # ticker last fired at +last+. Go expresses this as
    # `Reset(framerate - time.Since(last)%framerate)`.
    private def next_tick_after(last : Time::Instant, interval : Time::Span) : Time::Instant
      now = Time.instant
      frame_ns = interval.total_nanoseconds
      elapsed_ns = (now - last).total_nanoseconds
      remainder = frame_ns > 0 ? elapsed_ns % frame_ns : 0_i64
      now + (frame_ns - remainder).nanoseconds
    end

    private def stop_renderer(kill : Bool)
      if renderer = @renderer
        if done = @renderer_done
          done.send(nil) rescue nil
          @renderer_done = nil
        end
        # Wait for the renderer fiber to actually exit, so flush/close below
        # cannot interleave with a tick. The timeout only covers a fiber that
        # already died (its exception is reported via handle_runtime_exception).
        if exited = @renderer_exited
          select
          when exited.receive
          when timeout(1.second)
          end
          @renderer_exited = nil
        end
        unless kill
          keep_write_err(renderer.flush(true)[1])
        end
        keep_write_err(renderer.close)
      end
    end

    # Restores the terminal to a usable state and signals for the program to
    # be killed. Go restores it here rather than waiting for Run's shutdown so
    # a panicking Batch/Sequence command cannot leave the terminal in raw mode
    # while the event loop is busy.
    private def handle_runtime_exception(ex : Exception)
      if @disable_catch_panics
        @errs.send(ex) rescue nil
      else
        @errs.send(ProgramPanicError.new("program experienced a panic: #{ex.message}")) rescue nil
      end
      shutdown(true)
    end

    # Installs the SIGINT/SIGTERM traps.
    #
    # They forward every signal, not only the first, and stay installed until
    # #stop_signal_handler runs at the end of #run — after the terminal has been
    # restored. A signal that arrives while the terminal is being restored is
    # then caught and dropped (see the @shutdown_done guard) instead of taking
    # the runtime's default path, which would kill the process before the
    # terminal is restored (#1849).
    private def start_signal_handler
      return if @disable_signal_handler
      return if @ignore_signals

      {% if flag?(:unix) %}
        Signal::INT.trap do
          # Match Go's async signal delivery model: don't send directly from
          # the trap callback, which can race Crystal's scheduler internals.
          # The detached fiber also means a pending send cannot block shutdown
          # (Go needed a context-aware select for that).
          spawn { send(InterruptMsg.new) unless @ignore_signals || @shutdown_done }
        end

        Signal::TERM.trap do
          spawn { send(QuitMsg.new) unless @ignore_signals || @shutdown_done }
        end
        @signals_installed = true
      {% end %}
    end

    # Restores the default signal actions. Runs at the end of #run, not when
    # shutdown starts: Go keeps its signal subscription alive until Run
    # returns, so a second SIGINT during shutdown cannot kill the process
    # before the terminal is restored.
    private def stop_signal_handler
      return unless @signals_installed

      @signals_installed = false
      {% if flag?(:unix) %}
        Signal::INT.reset
        Signal::TERM.reset
      {% end %}
    end

    # Matches Go's shouldQuerySynchronizedOutput terminal heuristic.
    private def should_query_synchronized_output(environ : Ultraviolet::Environ) : Bool
      term_type = environ.getenv("TERM")
      term_program, has_term_program = environ.lookup_env("TERM_PROGRAM")
      _ssh_tty, has_ssh_tty = environ.lookup_env("SSH_TTY")
      _wt_session, has_wt_session = environ.lookup_env("WT_SESSION")

      (!has_term_program && !has_ssh_tty) ||
        has_wt_session ||
        (has_term_program && !term_program.includes?("Apple") && !has_ssh_tty) ||
        queries_synchronized_output?(term_type)
    end

    # Terminals known to support synchronized output queries.
    private def queries_synchronized_output?(term_type : String) : Bool
      {"ghostty", "wezterm", "alacritty", "kitty", "rio"}.any? do |name|
        term_type.includes?(name)
      end
    end
  end

  # ExecutionContext provides context for program execution
  # Similar to Go's context.Context
  class ExecutionContext
    @cancelled : Bool = false
    @cancel_proc : Proc(Nil)? = nil

    def self.default
      new
    end

    def cancel
      return if @cancelled
      @cancelled = true
      @cancel_proc.try &.call
    end

    def cancelled?
      @cancelled
    end

    def on_cancel(&block : -> Nil)
      if @cancelled
        block.call
      else
        @cancel_proc = block
      end
    end
  end

  # ProgramOption is a function that configures a Program
  alias ProgramOption = Proc(Program, Nil)

  # Create a new program with the given model and options
  def self.new_program(model : Model, *options : ProgramOption) : Program
    program = Program.new(model)
    options.each(&.call(program))
    program
  end

  # Quit returns a command that signals the program to quit
  def self.quit : Cmd
    -> : Msg? { QuitMsg.new }
  end

  # Suspend returns a command that suspends the program
  def self.suspend : Cmd
    -> : Msg? { SuspendMsg.new }
  end

  # Interrupt returns a command that interrupts the program
  def self.interrupt : Cmd
    -> : Msg? { InterruptMsg.new }
  end

  # KeyMod constants from mod.go
  # These are aliases to Ultraviolet values for API compatibility
  ModShift      = Ultraviolet::ModShift
  ModAlt        = Ultraviolet::ModAlt
  ModCtrl       = Ultraviolet::ModCtrl
  ModMeta       = Ultraviolet::ModMeta
  ModHyper      = Ultraviolet::ModHyper
  ModSuper      = Ultraviolet::ModSuper
  ModCapsLock   = Ultraviolet::ModCapsLock
  ModNumLock    = Ultraviolet::ModNumLock
  ModScrollLock = Ultraviolet::ModScrollLock
end

# Require ultraviolet shard (core terminal library)
require "ultraviolet"

# Require Tea-specific extensions to ultraviolet types (adds enum methods)
require "./tea/ultraviolet"

# Require all message types
require "./tea/messages"
require "./tea/program_resume"
require "./tea/program_status"
require "./tea/commands"
require "./tea/key"
require "./tea/mouse"
require "./tea/screen"
require "./tea/options"
require "./tea/clipboard"
require "./tea/exec"

# Require renderer implementations
require "./tea/renderer"
require "./tea/cursed_renderer"
require "./tea/nil_renderer"

# Require TTY and signal handling
require "./tea/tty"

# Require logging
require "./tea/logging"

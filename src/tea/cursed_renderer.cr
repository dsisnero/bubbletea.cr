# Cursed renderer for Tea v2-exp
# Ported from Go cursed_renderer.go
# This is the main renderer implementation that handles terminal output

require "colorful"

module Tea
  # Crystal idiom would use writer-style setters (`logger=`, `color_profile=`,
  # `width_method=`), but this file keeps Go-parity method names.
  # CursedRenderer is the main terminal renderer implementation
  # It handles screen buffer management, cursor control, and terminal output
  class CursedRenderer
    include Renderer

    # Output writer
    @w : IO

    # Buffer for accumulating output before flush
    @buf : IO::Memory

    # Terminal renderer from ultraviolet. Exposed for the same reason as
    # Program#renderer: Go's in-package tests position the cursor with
    # `r.scr.SetPosition`, and this port's specs need the same seam. Production
    # code never touches it.
    getter scr : Ultraviolet::TerminalRenderer

    # on_query is called when the renderer writes a terminal query, so the
    # program can drain the reply before handing the terminal back. See
    # Program#note_query.
    property on_query : Proc(Nil)? = nil

    # Cell buffer for tracking screen state
    @cellbuf : Ultraviolet::ScreenBuffer

    # Last rendered view (for comparison)
    @last_view : View? = nil

    # Program Resume Protocol token from the environment, see
    # View#program_resume. Empty when the terminal doesn't support it.
    @resume_token : String

    # Environment variables
    @env : Ultraviolet::Environ

    # Terminal type ($TERM)
    @term : String

    # Terminal dimensions
    @width : Int32
    @height : Int32

    # Mutex for thread safety
    @mutex : Mutex

    # Color profile
    @profile : Ultraviolet::ColorProfile

    # Logger for debugging
    @logger : Ultraviolet::Logger? = nil

    # Current view being rendered
    @view : View

    # Optimization flags
    @hard_tabs : Bool = false # Use hard tabs for cursor movement
    @backspace : Bool = false # Use backspace for cursor movement
    @mapnl : Bool = false     # Map newline

    # Synchronized updates mode
    @syncd_updates : Bool = false

    # Starting flag (for restoring state after stop/start)
    @starting : Bool = false
    @unicode_core_mode : Bool = false

    # Pending erase: an erase was queued but not yet drained by flush.
    @pending_erase : Bool = false

    # A resize occurred and we are waiting for render to supply the new View.
    @view_stale : Bool = false

    # Whether input is disabled, in which case keyboard enhancement queries
    # are pointless and would leak terminal responses after exit.
    @no_input : Bool = false

    def initialize(w : IO, env : Ultraviolet::Environ, width : Int32, height : Int32)
      @w = w
      @buf = IO::Memory.new
      @env = env
      @term = env.getenv("TERM")
      @resume_token = env.getenv(Ansi::ProgramResumeTokenEnv)
      @width = width
      @height = height
      @mutex = Mutex.new
      @profile = Ultraviolet::ColorProfile.detect(w, env.items)
      @view = View.new

      # Initialize with a valid renderer; reset will fully configure it.
      @scr = Ultraviolet::TerminalRenderer.new(@buf, env.items)
      @cellbuf = Ultraviolet::ScreenBuffer.new(@width, @height)

      reset
    end

    # set_logger sets the logger for the renderer
    # ameba:disable Naming/AccessorMethodName
    def set_logger(logger : Ultraviolet::Logger)
      @mutex.synchronize do
        @logger = logger
      end
    end

    # ameba:enable Naming/AccessorMethodName

    # no_input disables keyboard enhancement requests. When the program runs
    # without input, the terminal's response to a keyboard enhancement query
    # would arrive after the program has exited and leak into the shell.
    def no_input=(no_input : Bool)
      @mutex.synchronize do
        @no_input = no_input
      end
    end

    # reset_keyboard_enhancements writes the sequences that reset keyboard
    # enhancement protocols when switching between the main and alt screens.
    # modifyOtherKeys has no stack, so it is reset in place; the Kitty keyboard
    # stack is popped, but only if we previously pushed an entry (i.e. this is
    # not the first render). With input disabled the protocol is never touched.
    private def reset_keyboard_enhancements(buf : IO::Memory)
      return if @no_input

      buf << Ansi::ResetModifyOtherKeys
      buf << Ansi.pop_kitty_keyboard(1) unless @last_view.nil?
    end

    # set_optimizations sets the cursor movement optimizations
    def set_optimizations(hard_tabs : Bool, backspace : Bool, mapnl : Bool)
      @mutex.synchronize do
        @hard_tabs = hard_tabs
        @backspace = backspace
        @mapnl = mapnl
        @scr.tab_stops = @hard_tabs ? @width : -1
        @scr.backspace = @backspace
        @scr.map_newline = @mapnl
      end
    end

    # start starts the renderer
    # Implements renderer interface
    def start
      @mutex.synchronize do
        @starting = true

        # close disables Unicode mode; restore it for negotiated grapheme
        # widths.
        if @cellbuf.method == GRAPHEME_WIDTH_METHOD
          @scr.write_string(Ansi::SetModeUnicodeCore)
        end

        return unless last = @last_view

        # Enable alt screen if requested
        if last.alt_screen?
          enable_alt_screen(true, true)
        end

        # Enable cursor if visible
        enable_text_cursor(last.cursor != nil)

        # Set cursor properties
        if cursor = last.cursor
          # Set cursor color
          if color = cursor.color
            hex = color.hex
            @scr.write_string(Ansi.set_cursor_color(hex))
          end

          # Set cursor style
          style = Tea.encode_cursor_style(cursor.style, cursor.style.to_s.includes?("Blinking"))
          if style != 0 && style != 1
            @scr.write_string(Ansi.set_cursor_style(style))
          end
        end

        # Set foreground color
        if fg = last.foreground_color
          hex = fg.hex
          @scr.write_string(Ansi.set_foreground_color(hex))
        end

        # Set background color
        if bg = last.background_color
          hex = bg.hex
          @scr.write_string(Ansi.set_background_color(hex))
        end

        # Enable bracketed paste unless disabled
        unless last.disable_bracketed_paste?
          @scr.write_string(Ansi::SetModeBracketedPaste)
        end

        # Enable focus reporting
        if last.report_focus?
          @scr.write_string(Ansi::SetModeFocusEvent)
        end

        # Set mouse mode
        case last.mouse_mode
        when MouseMode::None
          # No mouse
        when MouseMode::CellMotion
          @scr.write_string(Ansi::SetModeMouseButtonEvent + Ansi::SetModeMouseExtSgr)
        when MouseMode::AllMotion
          @scr.write_string(Ansi::SetModeMouseAnyEvent + Ansi::SetModeMouseExtSgr)
        end

        # Set window title
        if last.window_title != ""
          @scr.write_string(Ansi.set_window_title(last.window_title))
        end

        # Set progress bar
        if pb = last.progress_bar
          set_progress_bar(pb)
        end

        # Report the program status; it is left in place on close.
        if ps = last.program_status
          set_program_status(nil, ps)
        end

        if pr = last.program_resume
          # Another program may have replaced the record while we were away.
          set_program_resume(pr)
        end

        # Enable keyboard enhancements
        unless @no_input
          @scr.write_string(Ansi::SetModifyOtherKeys2)

          # The entry was popped when the renderer was stopped, so push a
          # fresh one for the screen we're about to restore.
          kitty_flags = keyboard_enhancements_flags(last.keyboard_enhancements)
          @scr.write_string(Ansi.push_kitty_keyboard(kitty_flags))
        end
      end
    end

    # close closes the renderer and flushes any remaining data
    # Implements renderer interface
    def close : Exception?
      @mutex.synchronize do
        if last = @last_view
          # Pop the keyboard protocol of the last screen used; the other
          # screen was popped when we switched. With input disabled we never
          # pushed an entry, so there is nothing to pop.
          unless @no_input
            @buf << Ansi::ResetModifyOtherKeys
            @buf << Ansi.pop_kitty_keyboard(1)
          end

          # Go to bottom of screen regardless of mode.
          @scr.move_to(0, @cellbuf.height - 1)
          @scr.flush

          if last.alt_screen?
            enable_alt_screen(false, true)
          else
            # For non-altscreen, erase below
            @scr.write_string(Ansi::EraseScreenBelow)
          end

          # Show cursor if it was hidden
          if last.cursor.nil?
            enable_text_cursor(true)
          end

          # Reset bracketed paste
          unless last.disable_bracketed_paste?
            @scr.write_string(Ansi::ResetModeBracketedPaste)
          end

          # Reset focus reporting
          if last.report_focus?
            @scr.write_string(Ansi::ResetModeFocusEvent)
          end

          # Reset mouse mode
          case last.mouse_mode
          when MouseMode::None
            # No mouse
          when MouseMode::CellMotion, MouseMode::AllMotion
            @scr.write_string(Ansi::ResetModeMouseButtonEvent +
                              Ansi::ResetModeMouseAnyEvent +
                              Ansi::ResetModeMouseExtSgr)
          end

          # Clear window title
          if last.window_title != ""
            @scr.write_string(Ansi.set_window_title(""))
          end

          # Reset cursor
          if cursor = last.cursor
            style = Tea.encode_cursor_style(cursor.style, cursor.style.to_s.includes?("Blinking"))
            if style != 0 && style != 1
              @scr.write_string(Ansi.set_cursor_style(0))
            end

            if cursor.color
              @scr.write_string(Ansi::ResetCursorColor)
            end
          end

          # Reset colors
          if last.background_color
            @scr.write_string(Ansi::ResetBackgroundColor)
          end

          if last.foreground_color
            @scr.write_string(Ansi::ResetForegroundColor)
          end

          # Reset progress bar
          if pb = last.progress_bar
            if pb.state != ProgressBarState::None
              @scr.write_string(Ansi::ResetProgressBar)
            end
          end
        end

        # Reset unicode mode
        if @unicode_core_mode
          @scr.write_string(Ansi::ResetModeUnicodeCore)
        end

        @scr.flush

        # Write buffer to output
        if @buf.size > 0
          if logger = @logger
            logger.printf("output: %s", @buf.to_s)
          end

          @w.write(@buf.to_slice)
          @w.flush
        end

        # Preserve cursor position across reset.
        x, y = @scr.position

        # Reset renderer state. @mutex is already held here, so use the
        # unlocked variant instead of re-entering the non-reentrant mutex.
        reset_unlocked
        @scr.set_position(x, y)

        nil
      end
    rescue ex
      ex
    end

    # write_string writes a string to the renderer's output
    # Implements renderer interface
    def write_string(content : String) : Tuple(Int32, Exception?)
      @mutex.synchronize do
        {@scr.write_string(content), nil}
      end
    rescue ex
      {0, ex}
    end

    # flush flushes the renderer's buffer to the output. Returns whether there
    # was anything to draw, plus any error.
    # Implements renderer interface
    def flush(closing : Bool) : Tuple(Bool, Exception?)
      @mutex.synchronize do
        flush_locked(closing)
      end
    end

    # query writes a terminal query and reports it to #on_query.
    private def query(sequence : String)
      @scr.write_string(sequence)
      @on_query.try &.call
    end

    # flush_locked is #flush for callers that already hold @mutex.
    private def flush_locked(closing : Bool) : Tuple(Bool, Exception?)
      # A resize invalidated the frame; wait for render to supply the new one
      # so a tick in the race window cannot draw the stale view.
      return {false, nil} if !closing && @view_stale

      view = @view
      last_view = @last_view
      frame_width = @width
      frame_height = view.content.empty? ? 0 : @height
      content = Ultraviolet::StyledString.new(view.content)

      unless view.alt_screen?
        content_height = content.height
        frame_height = content_height if content_height != frame_height
      end

      frame_area = Ultraviolet.rect(0, 0, frame_width, frame_height)

      # An empty screen buffer has zero width as well as zero height.
      if frame_area.dy == 0
        frame_area = Ultraviolet.rect(frame_area.min.x, frame_area.min.y, 0, 0)
      end

      if @starting && @hard_tabs
        @scr.write_string(Ansi::SetTabEvery8Columns)
      end

      # Oversized inline frames retain only the rows that fit on the screen.
      held = frame_area
      if held.max.y > @height
        held = Ultraviolet.rect(held.min.x, held.min.y, held.dx, @height - held.min.y)
      end

      if !@starting && !closing && !@pending_erase && last_view && view_equals(last_view, view) && held == @cellbuf.bounds
        # No changes, nothing to do.
        return {false, nil}
      end

      @starting = false
      @pending_erase = false

      if frame_area != @cellbuf.bounds
        @scr.erase
        @cellbuf.touched = Array(Ultraviolet::LineData?).new(frame_height, nil)
        @cellbuf.resize(frame_width, frame_height)
      end

      @cellbuf.clear
      content.draw(@cellbuf, @cellbuf.bounds)

      if frame_height > @height
        (frame_height - @height).times { @cellbuf.lines.shift? }
      end

      should_update_alt_screen = if last_view
                                   last_view.alt_screen? != view.alt_screen?
                                 else
                                   view.alt_screen?
                                 end
      if should_update_alt_screen
        # Update internal renderer mode, but defer escape sequence emission
        # so it can be wrapped with cursor visibility/sync updates.
        enable_alt_screen(view.alt_screen?, false)
      end

      if last_view.nil? || view.disable_bracketed_paste? != last_view.disable_bracketed_paste?
        if !view.disable_bracketed_paste?
          @scr.write_string(Ansi::SetModeBracketedPaste)
        elsif last_view
          @scr.write_string(Ansi::ResetModeBracketedPaste)
        end
      end

      if last_view.nil? || last_view.report_focus? != view.report_focus?
        if view.report_focus?
          @scr.write_string(Ansi::SetModeFocusEvent)
        elsif last_view
          @scr.write_string(Ansi::ResetModeFocusEvent)
        end
      end

      if last_view.nil? || view.mouse_mode != last_view.mouse_mode
        case view.mouse_mode
        when MouseMode::None
          if last_view && last_view.mouse_mode != MouseMode::None
            @scr.write_string(Ansi::ResetModeMouseButtonEvent +
                              Ansi::ResetModeMouseAnyEvent +
                              Ansi::ResetModeMouseExtSgr)
          end
        when MouseMode::CellMotion
          if last_view && last_view.mouse_mode == MouseMode::AllMotion
            @scr.write_string(Ansi::ResetModeMouseAnyEvent)
          end
          @scr.write_string(Ansi::SetModeMouseButtonEvent + Ansi::SetModeMouseExtSgr)
        when MouseMode::AllMotion
          if last_view && last_view.mouse_mode == MouseMode::CellMotion
            @scr.write_string(Ansi::ResetModeMouseButtonEvent)
          end
          @scr.write_string(Ansi::SetModeMouseAnyEvent + Ansi::SetModeMouseExtSgr)
        end
      end

      if last_view.nil? || view.window_title != last_view.window_title
        if last_view || !view.window_title.empty?
          @scr.write_string(Ansi.set_window_title(view.window_title))
        end
      end

      keyboard_changed = if last_view
                           view.keyboard_enhancements != last_view.keyboard_enhancements ||
                             view.alt_screen? != last_view.alt_screen?
                         else
                           true
                         end

      # Skipped entirely when input is disabled: the enhancements only
      # affect keyboard input, and querying the terminal would leave its
      # response unconsumed, leaking into the shell after the program exits.
      if !@no_input && keyboard_changed
        @scr.write_string(Ansi::SetModifyOtherKeys2)

        kitty_flags = keyboard_enhancements_flags(view.keyboard_enhancements)
        if last_view.nil? || view.alt_screen? != last_view.alt_screen?
          # First render or screen switch: the previous screen's entry (if
          # any) is popped below, so push a fresh one for this screen.
          @scr.write_string(Ansi.push_kitty_keyboard(kitty_flags))
        else
          # Only the flags changed while the same screen stays active.
          # Update the topmost stack entry in place instead of popping and
          # re-pushing, so a keyboard change doesn't churn the stack.
          @scr.write_string(Ansi.kitty_keyboard(kitty_flags, 1))
        end
        query(Ansi::RequestKittyKeyboard) unless closing
      end

      cc = view.cursor.try(&.color)
      lcc = last_view.try(&.cursor).try(&.color)
      lfg = last_view.try(&.foreground_color)
      lbg = last_view.try(&.background_color)

      [
        {cc, lcc, Ansi::ResetCursorColor, ->(hex : String) { Ansi.set_cursor_color(hex) }},
        {view.foreground_color, lfg, Ansi::ResetForegroundColor, ->(hex : String) { Ansi.set_foreground_color(hex) }},
        {view.background_color, lbg, Ansi::ResetBackgroundColor, ->(hex : String) { Ansi.set_background_color(hex) }},
      ].each do |entry|
        new_color, old_color, reset_seq, setter = entry
        next if color_equal(new_color, old_color)

        if new_color.nil?
          @scr.write_string(reset_seq)
        elsif color = new_color
          @scr.write_string(setter.call(color.hex))
        else
          # no-op
        end
      end

      cc_style = 0
      lc_style = 0
      if ccur = view.cursor
        cc_style = Tea.encode_cursor_style(ccur.style, ccur.style.to_s.includes?("Blinking"))
      end
      if lcur = last_view.try(&.cursor)
        lc_style = Tea.encode_cursor_style(lcur.style, lcur.style.to_s.includes?("Blinking"))
      end
      @scr.write_string(Ansi.set_cursor_style(cc_style)) if cc_style != lc_style

      progress_changed = if last_view.nil?
                           if progress = view.progress_bar
                             progress.state != ProgressBarState::None
                           else
                             false
                           end
                         elsif last_view.progress_bar.nil? != view.progress_bar.nil?
                           true
                         elsif (last_progress = last_view.progress_bar) && (progress = view.progress_bar)
                           last_progress != progress
                         else
                           false
                         end
      if progress_changed
        set_progress_bar(view.progress_bar)
      end

      # Report the program status if it changed.
      last_status = last_view.try(&.program_status)
      unless program_status_equals(last_status, view.program_status)
        set_program_status(last_status, view.program_status)
      end

      # Report how to resume the program if it changed.
      unless program_resume_equals(last_view.try(&.program_resume), view.program_resume)
        set_program_resume(view.program_resume)
      end

      @scr.render(@cellbuf)

      if cur = view.cursor
        @scr.move_to(cur.x, cur.y)
      elsif !view.alt_screen?
        x, y = @scr.position
        @scr.move_to(0, y) if x >= @width - 1
      end

      @scr.flush

      has_updates = @buf.size > 0
      did_show_cursor = !last_view.nil? && !last_view.cursor.nil?
      show_cursor = !view.cursor.nil?
      hide_cursor = !show_cursor
      should_update_cursor_vis = last_view.nil? || did_show_cursor != show_cursor || should_update_alt_screen

      output_buf = IO::Memory.new
      if should_update_alt_screen
        # We always reset keyboard enhancements when switching screens
        # because the terminal is expected to have two different keyboard
        # registries for main and alt screens.
        reset_keyboard_enhancements(output_buf)
        if view.alt_screen?
          output_buf << Ansi::SetModeAltScreenSaveCursor
        else
          output_buf << Ansi::ResetModeAltScreenSaveCursor
        end
      end

      if @syncd_updates
        output_buf << Ansi::SetModeSynchronizedOutput if has_updates
        output_buf << Ansi::ResetModeTextCursorEnable if should_update_cursor_vis && hide_cursor
      elsif (should_update_cursor_vis && hide_cursor) || (has_updates && show_cursor && did_show_cursor)
        output_buf << Ansi::ResetModeTextCursorEnable
      end

      output_buf.write(@buf.to_slice) if has_updates

      if @syncd_updates
        output_buf << Ansi::SetModeTextCursorEnable if should_update_cursor_vis && show_cursor
        output_buf << Ansi::ResetModeSynchronizedOutput if has_updates
      elsif (should_update_cursor_vis && show_cursor) || (has_updates && show_cursor && did_show_cursor)
        output_buf << Ansi::SetModeTextCursorEnable
      end

      @buf.clear

      if output_buf.size > 0
        if logger = @logger
          logger.printf("output: %s", String.new(output_buf.to_slice))
        end
        @w.write(output_buf.to_slice)
        @w.flush
      end

      @last_view = view
      {true, nil}
    rescue ex
      # A failure mid-frame may have written part of the frame; report it as
      # work done so the caller doesn't park the ticker on an error.
      {true, ex}
    end

    # render renders a frame to the output
    # Implements renderer interface
    def render(view : View)
      @mutex.synchronize do
        # Keep our own copy of the arguments, so a model that reuses its array
        # can't change what we last reported.
        if pr = view.program_resume
          copy = view
          copy.program_resume = ProgramResume.new(args: pr.args.dup, dir: pr.dir)
          view = copy
        end
        @view = view
        @view_stale = false
      end
    end

    # reset resets the renderer's state to its initial state
    # Implements renderer interface
    def reset
      @mutex.synchronize do
        reset_unlocked
      end
    end

    # reset_unlocked performs the reset; the caller must hold @mutex.
    private def reset_unlocked
      @buf.clear
      scr = Ultraviolet::TerminalRenderer.new(@buf, @env.items)
      scr.color_profile = @profile
      scr.relative_cursor = true
      scr.fullscreen = false
      scr.tab_stops = @hard_tabs ? @width : -1
      scr.backspace = @backspace
      scr.map_newline = @mapnl
      {% if flag?(:windows) %}
        scr.scroll_optim = false
      {% else %}
        scr.scroll_optim = true
      {% end %}
      @scr = scr
      # Go's reset only rebuilds the terminal renderer, so the negotiated width
      # method survives a stop/start cycle; keep it across the new buffer.
      @cellbuf = Ultraviolet::ScreenBuffer.new(@width, @height, @cellbuf.method)
      # Go parity: reset keeps last_view so stop/start can re-push the
      # keyboard stack entry and restore the previous view state.
    end

    # insert_above inserts unmanaged lines above the renderer
    # Implements renderer interface
    def insert_above(content : String) : Exception?
      @mutex.synchronize do
        return if content.empty?

        # render only queues the latest view; the frame ticker draws it later,
        # so a print can arrive before the view the program just returned is on
        # the terminal. Draw that view first, so the lines go above what is
        # actually on screen: scrolling with the old frame's geometry can move
        # rows of the old frame into the scrollback, and a view that leaves the
        # alt screen hasn't left it yet, so the lines would be printed on the
        # alt screen and lost. A view that enters the alt screen is left for
        # later: until then, the lines are still printed on the normal screen,
        # where they persist.
        unless @view.alt_screen?
          if err = flush_locked(false)[1]
            return Exception.new("bubbletea: error flushing before insert above: #{err.message}")
          end
        end

        w = @cellbuf.width
        h = @cellbuf.height
        _x, y = @scr.position
        # Before the first flush, the cell buffer still has the terminal height
        # rather than the height of the current inline view.
        if @last_view.nil? && !@view.alt_screen?
          h = Ultraviolet::StyledString.new(@view.content).height
          y = 0 if y < 0
        end

        @buf << "\r"
        down = h - y - 1
        @buf << Ansi.cursor_down(down) if down > 0

        lines = content.split('\n', remove_empty: false)
        offset = lines.size
        lines.each do |line|
          # Measure with the active screen buffer's width method: when the
          # terminal doesn't enable Unicode-core mode the buffer stays on
          # WcWidth, and grapheme semantics would count a different number of
          # wrapped lines than the renderer (issue #1802).
          line_width = @cellbuf.width_method.call(line)
          if w > 0 && line_width > w
            offset += (line_width - 1) // w
          end
        end

        @buf << ("\n" * offset)
        up = offset + h - 1
        @buf << Ansi.cursor_up(up)
        @buf << Ansi.insert_line(offset)
        lines.each do |line|
          # Erase first: erasing after the line would delete its last cell when
          # the line exactly fills the width.
          @buf << Ansi::EraseLineRight
          @buf << line
          @buf << "\r\n"
        end

        @scr.set_position(0, 0)
        @w.write(@buf.to_slice)
        @w.flush
        @buf.clear

        nil
      end
    rescue ex
      ex
    end

    # syncd_updates= sets whether to use synchronized updates
    # Implements renderer interface
    def syncd_updates=(enabled : Bool)
      @mutex.synchronize do
        @syncd_updates = enabled
      end
    end

    # resize notify the renderer of a terminal resize
    # Implements renderer interface
    def resize(width : Int32, height : Int32)
      @mutex.synchronize do
        @scr.erase
        @width = width
        @height = height
        @scr.resize(width, height)
        @pending_erase = true
        @view_stale = true
      end
    end

    # set_color_profile sets the color profile
    # Implements renderer interface
    # ameba:disable Naming/AccessorMethodName
    def set_color_profile(profile : Ultraviolet::ColorProfile)
      @mutex.synchronize do
        @profile = profile
        @scr.color_profile = profile
      end
    end

    # ameba:enable Naming/AccessorMethodName

    # set_width_method sets terminal width calculation method
    # Implements renderer interface
    # ameba:disable Naming/AccessorMethodName
    def set_width_method(method : Ultraviolet::WidthMethod)
      @mutex.synchronize do
        if method != @cellbuf.method
          if method == GRAPHEME_WIDTH_METHOD
            # Turn on Unicode mode (2027) for accurate grapheme width
            # calculation.
            @scr.write_string(Ansi::SetModeUnicodeCore)
            @unicode_core_mode = true
          else
            # Turn off Unicode mode when switching away from grapheme width
            # calculation: some terminals keep rendering characters incorrectly
            # while it stays on.
            @scr.write_string(Ansi::ResetModeUnicodeCore)
            @unicode_core_mode = false
          end
        end
        @cellbuf.method = method
      end
    end

    # ameba:enable Naming/AccessorMethodName

    # clear_view blanks the current view's content, preserving terminal mode
    # flags such as AltScreen so the screen mode is restored correctly when the
    # program resumes after a subprocess exits. See issue #431.
    # Implements renderer interface
    def clear_view
      @mutex.synchronize do
        @view.content = ""
        @view.cursor = nil
      end
    end

    # clear_screen clears the screen
    # Implements renderer interface
    def clear_screen
      @mutex.synchronize do
        @scr.move_to(0, 0)
        @scr.erase
        @pending_erase = true
      end
    end

    # on_mouse handles a mouse event
    # Implements renderer interface
    def on_mouse(msg : MouseMsg) : Cmd?
      on_mouse_handler = @mutex.synchronize do
        @last_view.try(&.on_mouse)
      end
      if on_mouse_handler
        on_mouse_handler.call(msg)
      end
    end

    private def enable_alt_screen(enable : Bool, write : Bool)
      if enable
        @scr.save_cursor
        @buf << Ansi::SetModeAltScreenSaveCursor if write
        @scr.fullscreen = true
        @scr.relative_cursor = false
        @scr.erase
      else
        @scr.erase
        @scr.relative_cursor = true
        @scr.fullscreen = false
        @buf << Ansi::ResetModeAltScreenSaveCursor if write
        @scr.restore_cursor
      end
    end

    private def enable_text_cursor(enable : Bool)
      if enable
        @scr.write_string(Ansi::ShowCursor)
      else
        @scr.write_string(Ansi::HideCursor)
      end
    end

    private def set_progress_bar(pb : ProgressBar?)
      return unless pb

      seq = case pb.state
            when ProgressBarState::None
              Ansi::ResetProgressBar
            when ProgressBarState::Default
              Ansi.set_progress_bar(pb.value.to_i)
            when ProgressBarState::Error
              Ansi.set_error_progress_bar(pb.value.to_i)
            when ProgressBarState::Indeterminate
              Ansi::SetIndeterminateProgressBar
            when ProgressBarState::Warning
              Ansi.set_warning_progress_bar(pb.value.to_i)
            else
              ""
            end

      @scr.write_string(seq) unless seq.empty?
    end

    # Returns whether two colors are equal. A nil color stays distinct from any
    # other color so that resetting a color still works.
    #
    # Go needs a helper here because `color.Color` is an interface, and
    # comparing two values whose dynamic type is uncomparable (a struct holding
    # a slice) panics; it compares RGBA instead. Crystal has one color type,
    # `Colorful::Color`, a three-float struct whose structural `==` is the same
    # comparison (and cannot panic), so this delegates to it.
    #
    # `rgb255` is deliberately *not* used: it rounds to the 8-bit value written
    # to the terminal, which would treat two colors Go reports as different as
    # equal and change the number of frames drawn.
    private def color_equal(a : Colorful::Color?, b : Colorful::Color?) : Bool
      if a.nil? || b.nil?
        return a.nil? && b.nil?
      end
      a == b
    end

    private def view_equals(a : View?, b : View) : Bool
      return false unless a

      return false if a.content != b.content
      return false if a.alt_screen? != b.alt_screen?
      return false if a.disable_bracketed_paste? != b.disable_bracketed_paste?
      return false if a.report_focus? != b.report_focus?
      return false if a.mouse_mode != b.mouse_mode
      return false if a.window_title != b.window_title
      return false if !color_equal(a.foreground_color, b.foreground_color)
      return false if !color_equal(a.background_color, b.background_color)
      return false if !program_status_equals(a.program_status, b.program_status)
      return false if !program_resume_equals(a.program_resume, b.program_resume)
      return false if a.keyboard_enhancements != b.keyboard_enhancements

      # Compare cursors
      if (a.cursor.nil?) != (b.cursor.nil?)
        return false
      end

      if a_cursor = a.cursor
        if b_cursor = b.cursor
          return false if a_cursor.x != b_cursor.x
          return false if a_cursor.y != b_cursor.y
          return false if a_cursor.style != b_cursor.style
          return false if a_cursor.visible? != b_cursor.visible?
          return false if !color_equal(a_cursor.color, b_cursor.color)
        end
      end

      # Compare progress bars
      if (a.progress_bar.nil?) != (b.progress_bar.nil?)
        return false
      end

      if a_pb = a.progress_bar
        if b_pb = b.progress_bar
          return false if a_pb != b_pb
        end
      end

      true
    end

    private def program_status_equals(a : ProgramStatus?, b : ProgramStatus?) : Bool
      a == b
    end

    private def program_resume_equals(a : ProgramResume?, b : ProgramResume?) : Bool
      return a.nil? && b.nil? if a.nil? || b.nil?

      a.dir == b.dir && a.args == b.args
    end

    # Reports +pr+ to the terminal. When +pr+ is nil, or can't be reported, the
    # record is cleared so an outdated command isn't resumed. Nothing is sent
    # when the terminal didn't give us a token.
    private def set_program_resume(pr : ProgramResume?)
      return if @resume_token.empty?

      pid = Process.pid.to_i32
      now = Time.utc
      sequence = ""
      if pr
        sequence = Ansi.set_program_resume(@resume_token, pid, now, pr)
      end
      if sequence.empty?
        sequence = Ansi.clear_program_resume(@resume_token, pid, now)
      end
      @scr.write_string(sequence) unless sequence.empty?
    end

    # Reports whether the program is telling the terminal how to resume it.
    def reports_program_resume? : Bool
      @mutex.synchronize do
        return false if @resume_token.empty?

        last = @last_view
        return false unless last

        !last.program_resume.nil?
      end
    end

    # Reports +cur+ to the terminal. When +cur+ is nil, or addresses a
    # different record than +prev+, the record of +prev+ is cleared first.
    private def set_program_status(prev : ProgramStatus?, cur : ProgramStatus?)
      if prev && (cur.nil? || cur.id != prev.id)
        sequence = Ansi.clear_program_status_id(prev.id)
        @scr.write_string(sequence) unless sequence.empty?
      end

      if cur
        sequence = Ansi.set_program_status(cur)
        @scr.write_string(sequence) unless sequence.empty?
      end
    end

    private def keyboard_enhancements_flags(ke : KeyboardEnhancements) : Int32
      flags = 1 # always enable basic key disambiguation
      flags |= Ansi::KittyReportEventTypes if ke.report_event_types?
      flags |= Ansi::KittyReportAlternateKeys if ke.report_alternate_keys?
      flags |= Ansi::KittyReportAllKeysAsEscapeCodes if ke.report_all_keys?
      flags |= Ansi::KittyReportAssociatedKeys if ke.report_associated_text?
      flags
    end
  end

  # Factory method to create a new cursed renderer
  def self.new_cursed_renderer(w : IO, env : Ultraviolet::Environ, width : Int32, height : Int32) : CursedRenderer
    CursedRenderer.new(w, env, width, height)
  end
end

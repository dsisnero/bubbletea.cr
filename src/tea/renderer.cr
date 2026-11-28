# Renderer interface for Tea v2-exp
# Ported from Go renderer.go

module Tea
  # Width methods, mirroring Go's `ansi.WcWidth` and `ansi.GraphemeWidth`.
  # Crystal's `ultraviolet` represents a width method as a proc, so the port
  # keeps one canonical proc per method and compares against it: the renderer
  # has to know which method the cell buffer measures with (see `#start` and
  # `#insert_above`), and Go compares an enum there.
  def self.wcwidth_method : Ultraviolet::WidthMethod
    Ultraviolet::DEFAULT_WIDTH_METHOD
  end

  GRAPHEME_WIDTH_METHOD = ->(value : String) { Ansi.string_width(Ansi::Method::GraphemeWidth, value) }

  # Default and max framerate constants
  DEFAULT_FPS =  60
  MAX_FPS     = 120

  # Renderer is the interface for Bubble Tea renderers
  # Implementations: StandardRenderer (cursed_renderer.go), NilRenderer (nil_renderer.go)
  module Renderer
    # Start the renderer
    abstract def start

    # Close the renderer and flush any remaining data
    abstract def close : Exception?

    # Render a frame to the output
    abstract def render(view : View)

    # Flush the renderer's buffer to the output. Returns whether there was
    # anything to draw, so the caller can tell an idle screen from an active
    # one, plus any error.
    abstract def flush(closing : Bool) : Tuple(Bool, Exception?)

    # Reset the renderer's state to its initial state
    abstract def reset

    # Insert unmanaged lines above the renderer
    abstract def insert_above(content : String) : Exception?

    # Set whether to use synchronized updates
    abstract def syncd_updates=(enabled : Bool)

    # Set terminal width computation strategy
    # ameba:disable Naming/AccessorMethodName
    abstract def set_width_method(method : Ultraviolet::WidthMethod)
    # ameba:enable Naming/AccessorMethodName

    # Notify the renderer of a terminal resize
    abstract def resize(width : Int32, height : Int32)

    # Set the terminal color profile
    # ameba:disable Naming/AccessorMethodName
    abstract def set_color_profile(profile : Ultraviolet::ColorProfile)
    # ameba:enable Naming/AccessorMethodName

    # Clear the screen
    abstract def clear_screen

    # Blank the current view's content while preserving terminal mode flags
    # such as AltScreen, so the next flush writes no View output to the
    # terminal. Used before handing the terminal to a subprocess (see Exec and
    # ExecProcess) so the last View() does not leak to stdout and persist after
    # the subprocess exits. See issue #431.
    abstract def clear_view

    # Write a string to the renderer's output
    abstract def write_string(content : String) : Tuple(Int32, Exception?)

    # Handle a mouse event
    abstract def on_mouse(msg : MouseMsg) : Cmd?

    # Reports whether the program is telling the terminal how to resume it.
    # See `View#program_resume`.
    abstract def reports_program_resume? : Bool
  end

  # Note: Println and Printf are defined in exec.cr

  # Encode cursor style into DECSCUSR numeric value.
  # 1: blinking block, 2: steady block, 3: blinking underline,
  # 4: steady underline, 5: blinking bar, 6: steady bar.
  def self.encode_cursor_style(style : CursorStyle, blink : Bool) : Int32
    case style
    when CursorStyle::BlockBlinking
      1
    when CursorStyle::Block
      2
    when CursorStyle::UnderlineBlinking
      3
    when CursorStyle::Underline
      4
    when CursorStyle::BarBlinking
      5
    when CursorStyle::Bar
      6
    else
      # Fallback for future enum values that may still use blink flag semantics.
      base = 1
      blink ? base : base + 1
    end
  end

  # FPS constants for reference
  def self.default_fps : Int32
    DEFAULT_FPS
  end

  def self.max_fps : Int32
    MAX_FPS
  end
end

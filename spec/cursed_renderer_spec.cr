require "spec"
require "../src/bubbletea"

# Go parity helper: assert each expected sequence appears in order.
private def assert_in_order(got : String, *wants : String) : Nil
  rest = got
  wants.each do |want|
    idx = rest.index(want)
    raise "expected #{want.inspect} to appear after the previous sequences in #{got.inspect}" unless idx
    rest = rest[(idx + want.size)..]
  end
end

private def render_and_flush(renderer : Tea::CursedRenderer, view : Tea::View) : Nil
  renderer.render(view)
  if err = renderer.flush(false)[1]
    raise err
  end
end

private def new_test_renderer(output : IO::Memory) : Tea::CursedRenderer
  Tea::CursedRenderer.new(output, test_env, 80, 24)
end

# Environment used by the renderer specs (Go's newCursedRenderer default).
private def test_env : Ultraviolet::Environ
  Ultraviolet::Environ.new(["TERM=xterm-256color"])
end

private def alt_view(content : String) : Tea::View
  view = Tea::View.new(content)
  view.alt_screen = true
  view
end

# One "\n" per inserted line, plus the trailing newline after each printed
# line: the count that reveals how many rows the insertion reserved.
private def insert_newline_count(method : Ultraviolet::WidthMethod, line : String) : Int32
  output = IO::Memory.new
  renderer = Tea::CursedRenderer.new(output, test_env, 8, 4)
  renderer.set_width_method(method)
  if err = renderer.insert_above(line)
    raise err
  end
  output.to_s.count('\n')
end

private def enhancements_view(content : String, report_event_types : Bool) : Tea::View
  ke = Tea::KeyboardEnhancements.new
  ke.report_event_types = report_event_types
  view = Tea::View.new(content)
  view.keyboard_enhancements = ke
  view
end

describe Tea::CursedRenderer do
  describe "kitty keyboard stack" do
    it "restores the stack across stop/start and alt screen switches" do
      # Port of Go test TestCursedRenderer_restoresKittyKeyboardStack.
      output = IO::Memory.new
      renderer = new_test_renderer(output)
      renderer.start

      view = enhancements_view("hello", report_event_types: true)
      push_main = Ansi.push_kitty_keyboard(Ansi::KittyDisambiguateEscapeCodes | Ansi::KittyReportEventTypes)
      pop = Ansi.pop_kitty_keyboard(1)

      render_and_flush(renderer, view)

      # Stop the renderer (as on suspend or ExecProcess) and start it again:
      # close pops the stack entry, start pushes it back.
      if err = renderer.close
        raise err
      end
      renderer.start

      # Enter and leave the alt screen. The terminal keeps a separate Kitty
      # keyboard stack per screen, so each screen gets its own push and pop.
      view.alt_screen = true
      render_and_flush(renderer, view)
      view.alt_screen = false
      render_and_flush(renderer, view)

      if err = renderer.close
        raise err
      end

      got = output.to_s
      # The flags are pushed once per screen activation: the first flush,
      # the flush after the renderer was restarted, and on each screen
      # switch. start() itself does not write to the output.
      got.scan(push_main).size.should eq 4
      # One pop per stop/start cycle and per screen switch: closing pops the
      # current screen's entry, and switching screens pops the entry of the
      # screen being left.
      got.scan(pop).size.should eq 4
      # Every pop must come after a push: the stack is balanced when pushes
      # and pops alternate.
      assert_in_order(got,
        push_main, pop, # close pops the entry pushed by the first flush
        pop,            # entering the alt screen pops the resumed entry
        push_main, pop, # leaving the alt screen
        push_main, pop  # the resumed main screen entry and the final close
      )
      got.should_not contain(Ansi.kitty_keyboard(0, 1))
    end

    it "updates kitty keyboard flags in place" do
      # Port of Go test TestCursedRenderer_updatesKittyKeyboardFlagsInPlace.
      output = IO::Memory.new
      renderer = new_test_renderer(output)

      view = enhancements_view("hello", report_event_types: false)
      render_and_flush(renderer, view)

      # Changing the enhancement flags without switching screens updates the
      # current stack entry in place instead of pushing a new one.
      changed = enhancements_view("hello", report_event_types: true)
      render_and_flush(renderer, changed)

      want_update = Ansi.kitty_keyboard(
        Ansi::KittyDisambiguateEscapeCodes | Ansi::KittyReportEventTypes, 1)
      got = output.to_s
      got.should contain(want_update)
      assert_in_order(got,
        Ansi.push_kitty_keyboard(Ansi::KittyDisambiguateEscapeCodes),
        want_update
      )
      got.should_not contain(Ansi.pop_kitty_keyboard(1))
      got.scan(Ansi.push_kitty_keyboard(0)).size.should be <= 1
    end
  end

  describe "no input" do
    it "does not touch the keyboard protocols" do
      # Go parity: setNoInput disables enhancement requests so the terminal's
      # response cannot leak into the shell after the program exits.
      output = IO::Memory.new
      renderer = new_test_renderer(output)
      renderer.no_input = true
      renderer.start

      render_and_flush(renderer, enhancements_view("hello", report_event_types: true))

      if err = renderer.close
        raise err
      end

      got = output.to_s
      got.should_not contain(Ansi::SetModifyOtherKeys2)
      got.should_not contain(Ansi::ResetModifyOtherKeys)
      got.should_not contain(Ansi::RequestKittyKeyboard)
      got.should_not contain(Ansi.push_kitty_keyboard(0))
      got.should_not contain(Ansi.pop_kitty_keyboard(1))
    end
  end

  describe "unchanged frames" do
    it "skips an unchanged view" do
      # Port of Go test TestCursedRendererSkipsUnchangedView.
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 4, 3)
      renderer.start
      render_and_flush(renderer, Tea::View.new("hello"))

      output.clear
      drew, err = renderer.flush(false)
      err.should be_nil
      drew.should be_false
      output.to_s.should eq("")
    end

    it "draws changed empty and tall views" do
      # Port of Go test TestCursedRendererDrawsChangedEmptyAndTallViews.
      cases = [
        {"empty inline becomes nonempty", Tea::View.new(""), Tea::View.new("new")},
        {"empty alt screen becomes nonempty", alt_view(""), alt_view("new")},
        {"tall inline changes visible rows", Tea::View.new("a\nb\nc\nd\ne"), Tea::View.new("a\nb\nx\ny\nz")},
      ]

      cases.each do |name, before, after|
        output = IO::Memory.new
        renderer = Tea::CursedRenderer.new(output, test_env, 4, 3)
        renderer.start
        render_and_flush(renderer, before)

        output.clear
        renderer.render(after)
        drew, err = renderer.flush(false)
        err.should be_nil
        drew.should be_true, name
        output.to_s.empty?.should be_false, name
      end
    end

    it "skips unchanged empty and tall views" do
      # Port of Go test TestCursedRendererSkipsUnchangedEmptyAndTallViews.
      cases = [
        {"empty inline", Tea::View.new("")},
        {"empty alt screen", alt_view("")},
        {"tall inline", Tea::View.new("a\nb\nc\nd\ne\nf\ng")},
      ]

      cases.each do |name, view|
        output = IO::Memory.new
        renderer = Tea::CursedRenderer.new(output, test_env, 4, 3)
        renderer.start
        render_and_flush(renderer, view)

        # Measure only the second flush, after the initial frame is drawn.
        output.clear
        drew, err = renderer.flush(false)
        err.should be_nil
        drew.should be_false, name
        output.to_s.should eq(""), name
      end
    end

    it "does not draw a stale frame after a resize" do
      # Port of Go test TestCursedRenderer_resizeStaleFrame (issue #1780).
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 80, 24)

      renderer.render(alt_view("initial 80x24 content"))
      renderer.flush(false)
      output.clear

      # The ticker fires flush before render supplies the new view.
      renderer.resize(100, 30)
      renderer.flush(false)
      output.to_s.should eq("")

      # render now provides the view for the new size.
      renderer.render(alt_view("resized 100x30 content"))
      renderer.flush(false)
      output.to_s.should contain("resized 100x30 content")
    end
  end

  describe "colors" do
    # Port of Go test TestCursedRenderer_viewColorChanges (upstream 7ab4335,
    # v2.2.0): a color is compared by value, so the same color doesn't redraw
    # the view, a different color redraws it with the new sequence, and nil
    # resets it.
    #
    # Go also asserts that the same color built as a different `color.Color`
    # implementation doesn't redraw. Crystal has one color type
    # (`Colorful::Color`), so the equivalent arm builds the same value another
    # way.
    it "redraws only when the color changes" do
      red = Colorful::Color.hex("#ff0000")
      blue = Colorful::Color.hex("#0000ff")

      cases = [
        {"foreground", ->(c : Colorful::Color?) {
          v = Tea::View.new("hello")
          v.foreground_color = c
          v
        }, "10", "110"},
        {"background", ->(c : Colorful::Color?) {
          v = Tea::View.new("hello")
          v.background_color = c
          v
        }, "11", "111"},
        {"cursor", ->(c : Colorful::Color?) {
          v = Tea::View.new("hello")
          v.cursor = Tea::Cursor.new(color: c)
          v
        }, "12", "112"},
      ]

      cases.each do |name, build, code, reset|
        output = IO::Memory.new
        renderer = new_test_renderer(output)
        renderer.start

        render = ->(c : Colorful::Color?) do
          # View is a struct: let the builder mutate it, not this scope.
          renderer.render(build.call(c))
          drew, err = renderer.flush(false)
          raise err if err
          drew
        end

        render.call(red)
        output.to_s.should contain("\e]#{code};#ff0000\a"), name

        output.clear
        render.call(red).should be_false, name
        output.to_s.should eq(""), name

        # The same color built differently is the same value.
        output.clear
        render.call(Colorful::Color.new(1.0, 0.0, 0.0)).should be_false, name
        output.to_s.should eq(""), name

        render.call(blue)
        output.to_s.should contain("\e]#{code};#0000ff\a"), name

        output.clear
        render.call(nil)
        output.to_s.should contain("\e]#{reset}\a"), name
      end
    end
  end

  describe "unicode mode" do
    it "enables unicode mode for grapheme widths" do
      # Port of Go test TestCursedRendererEnablesUnicodeModeForGraphemeWidth.
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 10, 3)
      renderer.start
      renderer.set_width_method(Tea::GRAPHEME_WIDTH_METHOD)
      render_and_flush(renderer, Tea::View.new("hello"))

      output.to_s.should contain(Ansi::SetModeUnicodeCore)
    end

    it "does not enable unicode mode for wcwidth" do
      # Port of Go test TestCursedRendererWcWidthDoesNotEnableUnicodeMode.
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 10, 3)
      renderer.start
      renderer.set_width_method(Tea.wcwidth_method)
      render_and_flush(renderer, Tea::View.new("hello"))

      output.clear
      renderer.close
      output.to_s.should_not contain(Ansi::ResetModeUnicodeCore)

      # Discard shutdown output so only the resume sequence can satisfy the
      # assertion.
      output.clear
      renderer.start
      renderer.flush(false)
      output.to_s.should_not contain(Ansi::SetModeUnicodeCore)
    end

    it "restores unicode mode on resume" do
      # Port of Go test TestCursedRendererResumeRestoresUnicodeMode.
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 10, 3)
      renderer.start
      renderer.set_width_method(Tea::GRAPHEME_WIDTH_METHOD)
      render_and_flush(renderer, Tea::View.new("hello"))

      output.clear
      renderer.close
      output.to_s.should contain(Ansi::ResetModeUnicodeCore)

      # Discard shutdown output so only the resume sequence can satisfy the
      # assertion.
      output.clear
      renderer.start
      renderer.flush(false)
      output.to_s.should contain(Ansi::SetModeUnicodeCore)
    end
  end

  describe "queries" do
    # Port of Go test TestCursedRendererReportsQueries (upstream 585149e): the
    # keyboard enhancements query counts as a terminal query, so the program can
    # drain its reply before handing the terminal back.
    it "reports the queries it writes" do
      output = IO::Memory.new
      renderer = new_test_renderer(output)
      queries = 0
      renderer.on_query = -> { queries += 1 }

      renderer.render(Tea::View.new("hello"))
      renderer.flush(false)

      output.to_s.should contain(Ansi::RequestKittyKeyboard)
      queries.should eq(1)
    end
  end

  describe "insert above" do
    it "uses the view height before the first flush" do
      # Port of Go test TestCursedRenderer_insertAboveBeforeFirstFlush. Since
      # v2.2.0 the queued view is drawn first, so the insert makes room for one
      # line rather than for the terminal's height; an alt-screen view is still
      # inserted before its first flush (see the before-entering-alt-screen
      # spec), which is where the height fallback still matters.
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 80, 24)
      renderer.render(Tea::View.new("footer"))

      renderer.insert_above("startup")

      frame = "\r" + Ansi::EraseScreenBelow + "footer"
      insert = "\r\n" + Ansi.cursor_up(1) +
               Ansi.insert_line(1) + Ansi::EraseLineRight + "startup" + "\r\n"
      output.to_s.ends_with?(frame + insert).should be_true,
        "expected the frame then the insert, got #{output.to_s.inspect}"
    end

    it "reserves the right number of rows at line boundaries" do
      # Port of Go test TestCursedRenderer_insertAboveLineBoundaries.
      width = 40
      cases = [
        {"short", "-" * (width - 2) + "#", 1},
        {"exact width", "-" * (width - 1) + "#", 1},
        {"one cell over", "-" * width + "#", 2},
        {"two exact rows", "-" * (2 * width - 1) + "#", 2},
        {"three exact rows", "-" * (3 * width - 1) + "#", 3},
        {"wide characters", "界" * (width - 1) + "-#", 2},
        {"styled", "\e[31m" + "-" * (2 * width - 1) + "#" + Ansi::ResetStyle, 2},
        {"multiple lines", "-" * (width - 1) + "#\n" + "-" * (2 * width - 1) + "#", 3},
      ]

      cases.each do |name, line, rows|
        output = IO::Memory.new
        renderer = Tea::CursedRenderer.new(output, test_env, width, 2)
        renderer.render(Tea::View.new("view\nview"))
        # Draw the view first, then measure only the insert from the top of the
        # screen (Go's test flushes and resets `r.scr.SetPosition(0, 0)` here).
        renderer.flush(false)
        output.clear
        renderer.scr.set_position(0, 0)
        renderer.insert_above(line)

        got = output.to_s
        prefix = "\r" + Ansi.cursor_down(1) + ("\n" * rows) +
                 Ansi.cursor_up(rows + 1) + Ansi.insert_line(rows)
        got.starts_with?(prefix).should be_true,
          "#{name}: expected room for #{rows} terminal rows with prefix #{prefix.inspect}, got #{got.inspect}"

        line.split('\n', remove_empty: false).each do |part|
          if Ansi.string_width(part) % width == 0 && got.includes?(part + Ansi::EraseLineRight)
            fail "#{name}: erasing at the right margin would delete the inserted line's last cell"
          end
        end
      end
    end

    # Port of Go test TestCursedRenderer_insertAboveFlushesQueuedView
    # (upstream b681f23): render only queues the view, so a print must draw it
    # first or the scrollback is computed from the stale frame's geometry.
    it "flushes the queued view before inserting" do
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(
        output,
        Ultraviolet::Environ.new(["TERM=xterm-256color", "TERM_PROGRAM=Apple_Terminal"]),
        80,
        24,
      )

      render_and_flush(renderer, Tea::View.new("stale frame\nstale row"))
      output.clear
      renderer.render(Tea::View.new("current frame"))
      renderer.insert_above("committed block").should be_nil

      written = output.to_s
      current_at = written.index("current frame")
      committed_at = written.index("committed block")
      current_at.should_not be_nil
      committed_at.should_not be_nil
      # The queued view is on the terminal before the inserted lines.
      (current_at.not_nil! < committed_at.not_nil!).should be_true,
        "inserted scrollback before flushing the current frame: #{written.inspect}"
    end

    # Port of Go test TestCursedRenderer_insertAboveAfterLeavingAltScreen
    # (issue #1881): the line must be printed on the normal screen, after
    # leaving the alt screen, or it is lost with it.
    it "leaves the alt screen before printing a line" do
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 80, 24)
      render_and_flush(renderer, alt_view("alt screen view"))

      renderer.render(Tea::View.new("inline view"))
      renderer.insert_above("printed line").should be_nil
      renderer.flush(false)

      got = output.to_s
      assert_in_order(
        got,
        Ansi::SetModeAltScreenSaveCursor,
        Ansi::ResetModeAltScreenSaveCursor,
        "inline view",
        "printed line",
      )
      got.scan("printed line").size.should eq(1),
        "expected the line to be printed once, got #{got.inspect}"
    end

    # Port of Go test TestCursedRenderer_insertAboveBeforeEnteringAltScreen: the
    # line is printed on the normal screen, before entering the alt screen, so
    # it is still there after leaving it.
    it "prints before entering the alt screen" do
      output = IO::Memory.new
      renderer = Tea::CursedRenderer.new(output, test_env, 80, 24)
      render_and_flush(renderer, Tea::View.new("inline view"))

      renderer.render(alt_view("alt screen view"))
      renderer.insert_above("printed line").should be_nil
      renderer.flush(false)

      assert_in_order(
        output.to_s,
        "inline view",
        "printed line",
        Ansi::SetModeAltScreenSaveCursor,
        "alt screen view",
      )
    end

    it "measures lines with the active width method" do
      # Port of Go test TestCursedRenderer_insertAboveUsesActiveWidthMethod
      # (issue #1802). The family emoji is one grapheme cluster of width 2 but
      # four wide codepoints (width 8), so the wrapped-row count differs per
      # method: with an 8-column buffer grapheme width 8 fits in one row while
      # wcwidth 14 wraps to two.
      line = "👨‍👩‍👧‍👦aaaaaa"

      wc_width = insert_newline_count(Tea.wcwidth_method, line)
      wc_width.should eq(3)

      grapheme_width = insert_newline_count(Tea::GRAPHEME_WIDTH_METHOD, line)
      grapheme_width.should eq(2)
    end
  end
end

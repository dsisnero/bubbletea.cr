---
upstream_repo: "github.com/charmbracelet/bubbletea"
pinned_revision: "38ddf5f58cfb4d14bfe607bcac5af502ab9ed6d6"
import_mode: "submodule"
upstream_submodule_path: "vendor/bubbletea"
language: go
crystal_target: "src/"
inventory_dir: "plans/inventory/"
---

# Porting Parity — bubbletea.cr

## Source of Truth

- **Upstream**: `github.com/charmbracelet/bubbletea` at `v2.1.2`
- **Revision**: `38ddf5f58cfb4d14bfe607bcac5af502ab9ed6d6`
- **Path**: `vendor/bubbletea`
- **Previous baseline**: `v2.1.0` (`f9df43c`) — what the port itself still
  implements, and what every golden under `bubbletea-examples/spec/golden/` was
  captured against ([update plan](bubbletea-v2.1.2-update.md))

## Where we are

**Recently completed:** the shard bumps, the first example rewrites, Go's
`math/rand` stream, and the fixes they forced. Every parity golden is generated
from the pinned Go sources by `bubbletea-examples/goldens` — a small Go module
with one harness per example — the submodule builds against this repository's
`HEAD`, and its suite reports 85 examples, 0 failures, 4 pending.

- **Dependencies are current and the oracle matches them**: `ultraviolet`
  **1.1.7** (root and submodule), `bubbles` **v2.2.2** (tag), `vendor/bubbles`
  **v2.2.2**; `goldens/go.mod` replaces both pinned Go modules, so goldens are
  built from the same widget and runtime sources the port tracks.
- **`textinputs` is ported and green** — real `textinput` widgets with upstream
  styles, char limits, password echo, focus cycling, ctrl+r cursor-mode cycling
  and the submit button. Its capture is deterministic: `Init` returns nil (no
  `textinput.Blink`) and each phase is paced more than a frame apart. This is the
  template for the remaining five examples.
- **`bubbles.1` fixed** (`shards_issues/bubbles.1.md`): `Viewport.parseMatches`
  advanced a `String` by characters where Go advances bytes, so highlights
  vanished on any non-ASCII content; v2.2.2 uses `byte_slice` and `pager` is
  green again (1795-byte golden).
- **`dynamic-textarea` closed**: `bubbles`' `Textarea#prompt_view` now always
  applies `computedPrompt()`, as `vendor/bubbles` does, so the renderer stops
  rewriting gutter cells Go skips.
- **`file_picker` closed**: `humanize_bytes` was 1024-based and printed `KB`
  where Go's `go-humanize` is 1000-based.
- **RNG harnesses are reproducible**: `generate.py` forces
  `GODEBUG=randseednop=0`, so a harness that calls `rand.Seed` regenerates byte
  for byte.
- **Go's `math/rand` stream is replayable in Crystal**:
  `bubbletea-examples/src/support/go_rand.cr` ports `rngSource` — the 607-word
  lagged Fibonacci over the MIT cooked table — together with seed sanitizing
  (`seedrand`) and *both* `n`-reductions Go dispatches on: `Shuffle`'s
  multiply-and-reject `int31n` (Go 1.22+) and `Intn`/`Int31n`'s mask-or-modulo
  path. `goldens/randvectors` prints the oracle and `spec/go_rand_spec.cr`
  compares it line for line, while `spec/list_fancy_h_a_parity_spec.cr` proves
  the helper end to end: `list_fancy`'s item generator now shuffles through it
  and that spec is `it`, matching its pre-existing Go golden.
- **`tui_daemon_combo` is ported and green** — the real spinner (styled 206),
  `result` struct, daemon/TUI mode split (`-d`, non-TTY stdout →
  `WithoutRenderer`, log to stderr; TUI mode discards logs as Go does), Go's
  `rand.Int63n(899)+100` pause and rune-indexed emoji picker. Its capture
  scripts two fixed-duration job completions with `Init` nil and the
  completion's command dropped, so neither the spinner tick nor a random
  100-998ms pretend process is in play.
- **teatest's two open reports against this port are settled** — issue 4
  (control sequences differ from Go's v2 fixtures) is stale: the port now emits
  byte-identical startup/shutdown sequences to a Go capture of the same program
  (`bubbletea-examples/goldens/quickquit`), and
  `spec/startup_shutdown_sequences_spec.cr` pins them. Issue 5 (the capability
  query's position is scheduling-dependent) is *not* a port bug: Go puts the
  query wherever its first flush happens, before the frame after a tick or after
  the epilogue when a program quits first (probe: offset 0 at 20ms, 63 at 0ms).
  The port now waits for the renderer fiber to exit before its final flush and
  close, matching Go's unbuffered `rendererDone` rendezvous, so a tick cannot
  write after the epilogue; the residual `out1 == out2` flakiness is in
  teatest's test design (fixed by living past one frame or normalising the
  query).
- **Two more pendings closed, and `space` had a real bug** — `paginator` and
  `set_terminal_color` match their goldens byte for byte again (the renderer
  fixes from earlier in this stretch closed both), and `space`'s example never
  entered the alt screen because `.tap(&.alt_screen=(true))` did not call the
  setter; with the setter called explicitly its stream now matches Go through
  the first block row. The three still-pending specs (`focus_blur`, `space`,
  `textarea`) differ only in renderer *strategy* — Go inserts a cell under IRM,
  skips a cell it already drew, or emits more intermediate frames — so closing
  them needs a screen-level comparison, and no shard has an output parser
  (ultraviolet parses input, not output). A hand-rolled replay model was tried
  and dropped: without real terminal wrap semantics it produced wrong screens.
- **`list_fancy` is ported and green** — the model was already a faithful port
  (the plan's "approximation" note was stale); what was missing was a capture.
  The harness scripts add/choose/delete plus the title, pagination, help and
  status-bar toggles and drops the status-message timers, so the line cannot
  clear mid-capture.
- **`doom_fire` is ported and green** — the real palette rendering (ANSI 256
  colours, `▀` with the upper pixel as foreground and the lower as background),
  Go's `rand.Intn(3)` spread through the shared RNG helper, the upstream
  `height * 2` grid, and Go's rounded-duration footer. Its capture scripts four
  ticks with `Init` nil and the returned tick dropped, and pins the model's
  elapsed clock so the footer cannot flip between "0s" and "1s".
- **`clickable` is ported and green** — the real lipgloss layer compositor:
  a placed whitespace-filled background layer, one layer per dialog with a
  button layer inside it, `View#on_mouse` resolving presses through
  `Compositor#hit`, dialogs raised on click so z-order puts them on top, and
  the upstream styles (`RoundedBorder`, 36x8 dialog, hovered borders/buttons).
  Also the full shuffled word lists (56 adjectives, 41 nouns) with Go's
  `strings.Title` capitalisation and an opaque ksuid-shaped layer id.
- **`Key#string` delegates to ultraviolet again** — Go's `tea.Key.String()` is
  `uv.Key(k).String()` (`vendor/bubbletea/key.go:351`), but the port
  reimplemented it as "text, else keystroke" and so printed `" "` where Go
  prints `"space"` (ultraviolet has the `k.Text != " "` case;
  `vendor/ultraviolet/key.go:391`). `spec/key_spec.cr` pins the Go behaviour,
  including that a modified key carrying text reads as its text — real
  terminal input leaves `Text` empty for control keys.
- **`split_editors` is ported and green** — real textareas with the upstream
  styles (rounded/hidden borders, cursor line, placeholders), the `help`
  widget's short help, `join_horizontal`, and Go's cursor-offset logic (nil for
  a virtual cursor, otherwise offset by the widths of the editors to the left).
  Its capture is deterministic: `Init` is nil and a `tea.WithFilter` drops the
  virtual cursor's `BlinkMsg`s, which the tab key's focus command schedules.
- **`send_msg` is deterministic again**: its capture ran the spinner tick next
  to the renderer's frames and quit 1ms after the last result, so the final
  frame coalesced on some runs (roughly three in five). Both the harness and
  the spec now return nil from `Init` and pace every phase more than a frame
  apart, and the golden was regenerated from Go (643 bytes).

Three runtime bugs surfaced earlier in this stretch and are fixed here:

- `Program#run` recreated its `msgs`/`cmds` channels, so anything sent between
  `new_program` and `run` was dropped. Go delivers those messages; the event
  loop now keeps the channels `initialize` builds, with a regression spec.
- `start_renderer` slept `interval` and then did the flush work inside the loop,
  so repaints drifted to ~22-25ms where Go's `time.Ticker` holds 16.7ms, which
  changed how many frames `paginator` and `spinner` emit. The renderer now
  tracks a deadline and drops missed ticks.
- `spec/pipe_no_input_parity_spec.cr` ran `examples/pipe.cr`, a path that does
  not exist, so it only passed its exit-code assertion.

Earlier in the same stretch the raw-OSC program-status fallback was deleted, the
support query was split from the reply (`RequestProgramStatusSupportMsg`), and
the v2 control-sequence fixture was re-derived from Go.

**Baseline moved:** `vendor/bubbletea` is on `v2.1.2` (`38ddf5f`) and the
generated ledgers are re-based to it (`go_source_parity.tsv` unchanged at 573;
`go_test_parity.tsv` 40 → 68, the new release's tests are `missing`), but the port
and every golden are still v2.1.0 behaviour — [the update plan](bubbletea-v2.1.2-update.md)
carries the 24 commits to port, their targets, and the regeneration order. The
suite is green on that combination.

**Current focus:** close the documented `pending` specs; every example except
`glamour` (blocked on its shard) now has a faithful port with a Go golden.
**`v2.1.0` is not tagged yet** and must not be until those specs are resolved.

**Next up (in order):**

1. **Port `list_fancy`** — the last approximation (317 lines against the pin's
   476) and its main gaps are list delegate/pagination styling. Its own spec
   already fails only because the model is an approximation; `list_fancy H->a`
   is green, so the RNG is not the problem. `textinputs`, `tui_daemon_combo`,
   `split_editors`, `clickable` and `doom_fire` are done and are the shape to
   follow: rewrite the example against
   `vendor/bubbletea` at the pin, add `goldens/<name>/harness.go`, run
   `python3 goldens/generate.py <name>`, flip the spec to `it`. If a capture
   turns out timing-dependent, use the `textinputs` recipe: wrap the model so
   `Init` returns nil and pace each phase more than a frame apart. If a
   timer-driven message (a blink, a tick) still lands in the frame, filter it
   out on both sides, as `split_editors` does with `tea.WithFilter` and
   `capture.Options.Extra`.
   `clickable`, `doom_fire` and `list_fancy` draw on the RNG:
   `src/support/go_rand.cr` replays Go's stream, so their harnesses seed with
   `rand.Seed(1)` and their models use the helper rather than a seeded
   `Random`.

2. **Close the documented `pending` specs** (the exact 7 are listed below):

   - `paginator` and `textarea` — capture a scheduling-dependent frame count and
     need a normalized comparison instead of byte equality (one shared helper;
     `textarea`'s example is otherwise a faithful port). Their goldens are still
     the pre-v2.2.2 captures, so regenerate them when the helper lands.
   - `focus_blur` (`ultraviolet` has no IRM cell-insert fallback),
     `set_terminal_color` (Go clears with EL0; this port moves right, erases,
     steps back) and `space` (high-volume styled block redraw stream drifts in
     the renderer/lipgloss path) — upstream renderer work, each recording that
     the visible frame is identical. `space`'s golden is likewise pre-v2.2.2.
   - `spec/canvas_spec.cr` — the teatest-style spec is opt-in behind
     `-Dteatest` because the `teatest` dev shard is not declared in `shard.yml`,
     and it has no checked-in fixture (`spec/testdata/golden/canvas.golden`).
     It needs no build flag: current Crystal runs fibers without one, and
     parallelism is a runtime call (`Fiber::ExecutionContext.default.resize(n)`)
     when it is wanted.
     The golden-based `spec/canvas_parity_spec.cr` already passes, so this is
     optional coverage — do not confuse the two.
2. **`glamour`** — the last upstream example; it needs the `glamour` shard, which
   has no Crystal port, so it is blocked until that exists.
3. **Only then tag `v2.1.0`** — from this repository run `make format`,
   `make lint`, `make test`, `make check-parity`, `make parity-specs`, and
   `make build-examples`; in `bubbletea-examples`, with `lib/bubbletea` pinned
   to this repository's `HEAD`, run `crystal spec`.
4. **Re-derive the control-sequence fixture if either pin moves** —
   `spec/parity/v2_control_sequences_spec.cr` was verified against
   `vendor/bubbletea` `f9df43c` with ultraviolet `6b8d4ba` and `8ecbcf0`, and
   re-verified after the shard bumps to ultraviolet `1.1.11` (vendored
   `8ecbcf0`) and `ansi` `bd66c99`; the spec records the recipe.

### Exact pending inventory (4)

`spec/canvas_spec.cr` (teatest, needs its shard and fixture) · `focus_blur` ·
`space` · `textarea`.

Green and worth keeping green: every other example, including the ones this
stretch unblocked — `pager`, `textinputs`, `dynamic_textarea`, `file_picker`,
`capability`, `list_fancy` and its `H->a` variant, `tui_daemon_combo`,
`split_editors`, `clickable` and `doom_fire`.

### Resume in one line

Read this block, then from the repository root run `make format`,
`make lint`, `make test`, `make check-parity`, `make parity-specs`,
`make build-examples`, and in `bubbletea-examples` (with `lib/bubbletea` pinned
to this repository's `HEAD`) `crystal spec` — expect 160 library examples and
85 example specs, 0 failures, 4 pending. Then start at **Next up** item 1.

Work that must not be done here: `lib/` is patched and released separately, so
write shard bugs up in `shards_issues/<shard>.<n>.md` instead of editing it
(see **Known shard bugs**).

### Known shard bugs (fixed outside this repository)

`lib/` is patched and released separately, so these are written up in
`shards_issues/<shard>.<n>.md` — with a minimal Crystal-only repro, the Go
reference behaviour, root cause at `file:line` and a suggested fix — rather than
fixed in place. Update the file when a fix lands, then flip the spec.

- **`shards_issues/bubbles.1.md` — FIXED in `bubbles` `v2.2.2`.**
  `Viewport.parseMatches` desynced on any non-ASCII content, so search
  highlights were dropped or misplaced (the port advanced a `String` by
  characters where Go advances bytes). It is now `remaining.byte_slice(...)`, and
  `spec/pager_parity_spec.cr` is back to `it` and green (1795-byte golden).
- **`shards_issues/lipgloss.1.md`** — `Style#render` converts indexed colours to
  RGB under the `TrueColor` profile, so `Color("240")` renders `38;2;88;88;88`
  where Go renders `38;5;240`. Invisible under `NoTTY` captures; it changes bytes
  wherever a colour profile is active.

Earlier notes that blamed the `ultraviolet` renderer for the `textinputs`
trailing-space drift were wrong: both vendored renderers paint a styled trailing
space and trim a plain one, and the cell was wrong. `bubbles` main fixed it in
`1dc6521` (`fix(textinput): keep the placeholder cursor style out of later
views`), and `textinputs` is green.

### Chunk status

| Area | Status | Notes |
| ---- | ------ | ----- |
| Core runtime | Complete | `tea.go`, `commands.go`, `options.go`, `exec.go` |
| Terminal I/O | Complete | TTY delegated to `ultraviolet` (documented) |
| Input, messages, logging | Complete | Keys, mouse, clipboard, focus, paste |
| Upstream v2.0.8 upgrade | Complete | See roadmap section below |
| Upstream v2.0.9 upgrade | Complete | [Plan](bubbletea-v2.0.9-update.md) |
| Upstream v2.0.10 upgrade | Complete | [Plan](bubbletea-v2.0.10-update.md) |
| Upstream v2.1.0 upgrade | Complete | [Plan](bubbletea-v2.1.0-update.md) |
| Upstream v2.1.2 upgrade | Pinned; not yet ported | [Plan](bubbletea-v2.1.2-update.md) |
| Program Status Protocol | Complete | OSC 7501 types/encoder from `ansi`, replies typed by `ultraviolet` |
| Example parity | 63 of 64 files, all faithful | 63 examples have a Crystal file and every one is a faithful port with a Go golden, except `glamour`, which is blocked on its shard. Goldens are generated from the pinned Go sources by `bubbletea-examples/goldens`, with `vendor/bubbles` replaced in — see Next up. Examples whose frames contain random draws replay Go's `math/rand` stream through `src/support/go_rand.cr` |
| Lint baseline | Complete | `make lint` — 0 findings |
| Test-ledger audit | Complete | 37 ported, 3 skipped, 0 missing |

### Last known state (2026-11-24)

- Dependencies: `ultraviolet` `1.1.11` (root and submodule; `Terminal` is a
  facade over `TerminalScreen`, which Bubble Tea does not use — its renderer is
  built the way `vendor/bubbletea` `cursed_renderer.go` `reset()` builds it, so
  patch releases need no renderer change), `ansi` at `bd66c99` (1.1.9 moved
  the grapheme splitter into `ansi`: Go segments with `uniseg` in the decoder
  and `uax29` on screen, and the port now calls
  `Ansi::Grapheme.cluster_end` in both modes; boundaries are unchanged),
  `bubbles` pinned to the `v2.2.2` tag (it carries the viewport
  highlight and textarea/textinput fixes) with `vendor/bubbles` moved to
  `v2.2.2` to match (see below).
- `make format` — pass (target now scoped to `src spec`; the submodule's `lib/`
  made the previous unscoped run check vendored shards)
- `make lint` — pass (18 files, 0 findings)
- `make test` — pass (160 examples, 0 failures)
- `make check-parity` — pass (PARITY_DISCOVERY_BACKEND=regex)
- `make parity-specs` — pass (4 examples, 0 failures)
- `make build-examples` — pass after a forced rebuild (36 examples compile
  against this `src/`; the 25 that need the `bubbles` shard are skipped by
  design)
- `bubbletea-examples` `crystal spec` (with `lib/bubbletea` pinned to this
  repository's `HEAD`) — pass, 85 examples, 4 pending, 0 failures
- Ledgers: port 372 `ported` / 1 `partial` / 240 `skipped` (example programs
  live in the submodule); source 336 `mapped` / 237 `skipped`; tests
  36 `ported` / 1 `partial` / 3 `skipped`
- The fixture in `spec/parity/v2_control_sequences_spec.cr` is re-derived from
  Go and verified against the pinned sources; the example goldens are likewise
  produced by `bubbletea-examples/goldens`.
- Golden rule worth keeping: a golden must be reproducible by its own harness.
  `prevent_quit`'s was not — it matched bubbles v2.0.0, not the pin — because
  the resolver served the registry's `bubbles` instead of `vendor/bubbles`.
  `goldens/go.mod` now replaces both pinned Go modules, and
  `python3 goldens/generate.py <name>` run twice is the cheapest staleness
  check.

## Feature Roadmap

### Core Runtime (Complete)

- [x] **Program lifecycle** — `NewProgram`, `Program#Start`, `Program#Run`, `Program#Quit`, `Program#Wait`
  - Source: `tea.go` → `src/tea.cr`
  - Tests: `tea_test.go` → `spec/tea_spec.cr` (15 tests)

- [x] **Command system** — `Batch`, `Sequence`, `Every`, `Tick`, `RequestWindowSize`
  - Source: `commands.go` → `src/tea/commands.cr`
  - Tests: `commands_test.go` → `spec/commands_spec.cr` (4 tests)

- [x] **Program options** — `WithInput`, `WithOutput`, `WithAltScreen`, `WithMouseCellMotion`, `WithMouseAllMotion`, `WithReportFocus`, `WithFilter`
  - Source: `options.go` → `src/tea/options.cr`
  - Tests: `options_test.go` → `spec/options_spec.cr`

- [x] **External command execution** — `Exec`, `ExecProcess`
  - Source: `exec.go` → `src/tea/exec.cr`
  - Tests: `exec_test.go` → `spec/exec_spec.cr`

### Terminal I/O (Complete)

- [x] **TTY setup and restore** — Raw mode, input handling, signals
  - Source: `tty.go`, `tty_unix.go`, `input.go` → `src/tea/tty.cr`
  - Signals: `signals_unix.go`, `signals_windows.go` → `src/tea.cr` (via Crystal `Signal` module)
  - Termios: delegated to `ultraviolet` shard — **intentional divergence**

- [x] **Rendering pipeline** — `Renderer` interface, `CursedRenderer`, `NilRenderer`
  - Source: `renderer.go`, `cursed_renderer.go`, `nil_renderer.go` → `src/tea/renderer.cr`, `src/tea/cursed_renderer.cr`, `src/tea/nil_renderer.cr`

- [x] **Screen control** — `EnterAltScreen`, `ExitAltScreen`, `ClearScreen`, `ClearScrollArea`
  - Source: `screen.go` → `src/tea/screen.cr`
  - Tests: `screen_test.go` → `spec/screen_spec.cr`

### Input Handling (Complete)

- [x] **Key types and formatting** — Key type system, key combos, formatting helpers
  - Source: `key.go` → `src/tea/key.cr`

- [x] **Mouse events** — MouseEvent type, mouse button constants, formatting
  - Source: `mouse.go` → `src/tea/mouse.cr`

- [x] **Clipboard** — Read/Set/ReadPrimary/SetPrimary clipboard via OSC 52
  - Source: `clipboard.go` → `src/tea/clipboard.cr`
  - Tests: `spec/clipboard_spec.cr`

### Messages (Complete)

- [x] **Focus/Blur** — FocusMsg, BlurMsg
  - Source: `focus.go` → `src/tea/messages.cr`

- [x] **Keyboard enhancement** — EnableBracketedPaste, EnableReportFocus
  - Source: `keyboard.go` → `src/tea/messages.cr`

- [x] **Paste events** — PasteMsg, PasteStart, PasteEnd
  - Source: `paste.go` → `src/tea/messages.cr`

- [x] **Raw message** — RawMsg for unsupported sequences
  - Source: `raw.go` → `src/tea/messages.cr`

- [x] **Terminal capability queries** — Background/Foreground/Cursor color, cursor position
  - Source: `color.go`, `cursor.go`, `termcap.go`, `xterm.go` → `src/tea/messages.cr`

- [x] **Environment** — EnvMsg
  - Source: `environ.go` → `src/tea.cr`

- [x] **Color profile** — ANSI256/TrueColor handling
  - Source: `profile.go` → `src/tea.cr`

- [x] **Key modifiers** — ModCtrl, ModAlt, ModShift, ModMeta
  - Source: `mod.go` → `src/tea.cr`

### Logging (Complete)

- [x] **Log to file** — `LogToFile` option, log output redirection
  - Source: `logging.go` → `src/tea/logging.cr`
  - Tests: `logging_test.go` → `spec/logging_spec.cr`

### Example Parity (Complete)

- [x] **simple** — Basic bubbletea app
- [x] **pager** — Terminal pager with highlight parity
- [x] **lipgloss colors** — Color rendering parity
- [x] **control sequences** — V2 control sequence parity
- [x] Examples live in `bubbletea-examples/` submodule, specs in `spec/parity/`

### Upstream v2.0.8 Upgrade (Complete)

Upstream changes between v2.0.6 → v2.0.8: 2 files, +6/-4 lines (functional).

- [x] **Data race fix** — `cursedRenderer.onMouse` mutex-protected `lastView` access
  - Source: `cursed_renderer.go` → `src/tea/cursed_renderer.cr`
  - Upstream commits: `c60f0c5` (PR #1691)

- [x] **Nil input guard in RestoreTerminal** — skip `initInputReader` when `input` is nil
  - Source: `tea.go` → `src/tea.cr`
  - Upstream commits: `074596e` (PR #1680)

- [x] **Extended keyboard enhancements** — `SupportsAlternateKeys`, `SupportsAllKeysAsEscapeCodes`, `SupportsAssociatedText` methods on `KeyboardEnhancementsMsg`
  - Source: `keyboard.go` → `src/tea/messages.cr`
  - Upstream commits: `05df5ae`

- [x] **Conditional tab stops + keyboard_enhancements_flags helper** — Conditional tab stops based on `hardTabs`, extracted `keyboard_enhancements_flags` helper, tab stop restore on flush
  - Source: `cursed_renderer.go` → `src/tea/cursed_renderer.cr`
  - Upstream commits: `ac355fe`, `f25595a`

- [x] **TTY stdin terminal check + mapNl optimization** — Check `tty?` before opening TTY; conditional mapNl on non-Windows with no PTY input
  - Source: `tea.go` → `src/tea.cr`
  - Upstream commits: `66b7abd`

- [x] **Signal channel leak fix** — `ensure Signal::CONT.reset` in `suspend_process` prevents channel leak on resume
  - Source: `tty_unix.go` → `src/tea/tty.cr`
  - Upstream commits: `729f05c`

- [x] **UV→KeyboardEnhancements flag mapping fix** — Corrected `convert_uv_enhancements` to use per-flag `contains?` checks matching Go ANSI constants
  - Source: `tea.go` → `src/tea.cr`

### Upstream v2.0.9 Upgrade (Complete)

Detailed plan: [plans/bubbletea-v2.0.9-update.md](bubbletea-v2.0.9-update.md).
Patch release; 12 commits, functional changes in `cursed_renderer.go` plus
small fixes in `tea.go`, `key.go`, and `mouse.go`.

- [x] **Kitty keyboard stack restore** — push flags on activation, pop on
      stop/screen switch, update flags in place when only flags change
  - Source: `cursed_renderer.go` → `src/tea/cursed_renderer.cr`
  - Upstream commit: `0d3e281` (PR #1750)
- [x] **No-input renderer guard** — `no_input=` suppresses all keyboard
      enhancement output and queries so terminal responses cannot leak
  - Source: `tea.go` (`setNoInput`) → `src/tea.cr`, `src/tea/cursed_renderer.cr`
- [x] **`pendingErase`** — `resize`/`clear_screen` force a full redraw and
      `flush` cannot early-return
  - Source: `cursed_renderer.go` → `src/tea/cursed_renderer.cr`
  - Upstream commit: `faf4dcf` (PR #1755)
- [x] **`ProgressBarState#string` out-of-range** — returns `"Unknown"`
      instead of panicking
  - Source: `tea.go` → `src/tea.cr`
  - Upstream commit: `930e18c` (PR #1748)
- [x] **Media/mouse constants** — `KeyMediaRecord` and `MouseButton11`
      correctly alias the ultraviolet constants (already correct here)
  - Source: `key.go`, `mouse.go`
  - Upstream commits: `dc4b017` (#1757), `1862dfb` (#1754)
- [x] **Renderer reset deadlock fix** — `close` now uses an unlocked reset
      helper instead of re-entering the non-reentrant mutex (found by the new
      renderer tests)
- [x] **Parity fixture updated** — kitty sequences in
      `spec/parity/v2_control_sequences_spec.cr` now match the v2.0.9 goldens
      (`[=1;1u` → `[>1u`, `[=0;1u` → `[<1u`)

### Upstream v2.0.10 Upgrade (Complete)

Detailed plan: [plans/bubbletea-v2.0.10-update.md](bubbletea-v2.0.10-update.md).
Patch release; one behavioral commit plus a Go toolchain bump.

- [x] **Skip queries without input** — `execute_query` drops every terminal
      query that expects a reply when input is disabled (background,
      foreground and cursor color, clipboard reads, terminal version,
      termcap, cursor position) plus the startup synchronized-output /
      unicode-core probe
  - Source: `tea.go` (`executeQuery`) → `src/tea.cr`
  - Upstream commit: `8b10e22` (PR #1801, gum#1118)
- [x] **`RequestCursorPosition` command** — was only a direct print helper;
      now a program command that flows through the event loop and can be
      gated like the other queries
  - Source: `cursor.go` → `src/tea/messages.cr`
- [x] **Setters and `RawMsg` unchanged** — they do not expect replies
- [x] **Go 1.26 bump** — no Crystal impact
  - Upstream commit: `657aaae` (PR #1807)

### Upstream v2.1.0 Upgrade (Complete)

Detailed plan: [plans/bubbletea-v2.1.0-update.md](bubbletea-v2.1.0-update.md).
Minor release adding OSC 7501 program status, dimension fallback, and a signal
shutdown fix.

- [x] **Program Status Protocol (OSC 7501)** — types, `View#program_status`,
      renderer reporting (including clear-on-id-change and leave-on-close),
      support query and reply translation. `RequestProgramStatusSupportMsg`
      mirrors Go's unexported `programStatusSupportMsg`, so the query and the
      terminal's reply are distinct messages.
  - Source: `programstatus.go` → `src/tea/program_status.cr`
  - Upstream commit: `41bc626` (PR #1841)
  - Types/encoder: `ansi` shard; reply detection: `ultraviolet`'s
    `ProgramStatusSupportEvent`
- [x] **Fallback dimensions** — `COLUMNS`/`LINES` from the program (or process)
      environment, then 80x24; non-tty outputs keep their configured size
  - Source: `tty.go` → `src/tea/tty.cr`, `src/tea.cr`
  - Upstream commit: `96d69d2` (PR #1836)
- [x] **Signal shutdown guard** — skip delivery once shutdown started; Crystal
      traps use detached fibers, so the Go goroutine deadlock is structurally
      absent (divergence documented)
  - Source: `tea.go` → `src/tea.cr`
  - Upstream commit: `ff51ba4` (PR #1806)
- [x] **Documentation fixes** — no code change
  - Upstream commit: `33f6a40` (PR #1833)

## Inventory Summary

| Manifest | Ported/Mapped | Missing/Skipped | Total |
|----------|:------------:|:---------------:|:-----:|
| `go_port_inventory.tsv` | 373 | 237 (+3 skipped) | 613 |
| `go_source_parity.tsv` | 336 | 237 | 573 |
| `go_test_parity.tsv` | 37 | 0 (+3 skipped) | 40 |

- "Missing" items in port_inventory are mostly test/examples/tutorials — not API-level targets.
- Source parity "missing" items are test APIs, example files, and tutorial code that don't have direct Crystal source equivalents.
- `go_test_parity.tsv` has no `missing` rows. Three are `skipped`: the
  Go-goroutine-specific signal test and the two upstream example tests that are
  commented out/skipped. The rest are `ported` with a Crystal spec reference.

## Known Divergences

| Go Source | Crystal Treatment | Rationale |
|-----------|-------------------|-----------|
| `signals_unix.go`, `signals_windows.go` | Absorbed into `src/tea.cr` via Crystal `Signal` module | Crystal's signal handling is idiomatic and equivalent |
| `termios_bsd.go`, `termios_other.go`, `termios_unix.go`, `termios_windows.go` | Delegated to `ultraviolet` shard | Ultraviolet provides equivalent terminal raw-mode and size APIs |
| `tty_windows.go` | Not ported (Crystal's Windows TTY is OS-level) | Handled by ultraviolet on Windows |
| `logging.go` default-logger wiring | `log_to_file` opens the file; `log_to_file_with` configures a caller-supplied `LogOptionsSetter` | Crystal has no settable process-wide logger, so Go's `log.SetOutput` / `log.SetPrefix` have no global target; callers wire their own logger |
| Go signal-goroutine shutdown fix | Guarded detached fibers in `src/tea.cr` | Crystal traps already run off-fiber; no blocking shutdown path to fix |

## Verification

```bash
# Quality gates
make format
make lint
make test

# Parity drift checks (coarse ledgers in docs/)
make check-go-port-inventory
make check-go-source-parity
make check-go-test-parity

# Per-symbol ledger checks (stricter, plans/inventory/); these forward to the
# installed cross-language-crystal-parity skill
make check-port-inventory
make check-source-parity
make check-test-parity
make check-parity
make verify-parity-skill

# Example parity specs
make parity-specs

# Adversarial signoff
./scripts/verify_parity_adversarial.sh . vendor/bubbletea go 'crystal spec' 'go test ./...'
```

The per-symbol checks all pass; keep them green when touching the ledgers.

### Ledger composition

The port ledger tracks 613 upstream symbols and the source ledger 573 API items.
Everything outside `examples/` and `tutorials/` is `ported` (372) or `partial`
(1 — `LogToFile`, whose Go default-logger wiring has no Crystal target) or
`skipped` with a rationale (3 — the two upstream example tests that are
commented out and one signal test whose Go goroutine deadlock does not exist in
Crystal). The 237 symbols under `examples/` and `tutorials/` are `skipped` here
because those programs live in the `bubbletea-examples` submodule, where their
Go golden parity is tracked; this shard ships the library, not the example
programs.

The test ledger (40 rows) is 36 `ported`, 1 `partial` (`TestLogToFile`, see the
logging divergence) and 3 `skipped`, with no `missing` rows.

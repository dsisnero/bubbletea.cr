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

**Recently completed:** the last five example rewrites, Go's `math/rand` stream,
the pending-spec sweep, and the dependency and baseline work around them. Every
example except `glamour` is a faithful port with a Go golden, the library suite
is **167 examples**, and the submodule suite is **85 examples, 0 failures, 4
pending**.

**Baseline — read this before anything else.**
- Upstream pin: **`v2.1.2`** (`38ddf5f`), bumped 2026-11-24 from `v2.1.0`
  (`f9df43c`). The **port and every golden are still v2.1.0 behaviour**; the
  suite is green on that combination because both sides agree with each other.
  Work: [update plan](bubbletea-v2.1.2-update.md) ·
  [declaration delta](inventory/v2.1.2_delta_symbols.tsv).
- Dependencies: `ultraviolet` **1.1.11**, `ansi` **`bd66c99`** (root and
  submodule; 1.1.9 moved the grapheme splitter into `ansi`, so both of Go's
  segmentation modes go through `Ansi::Grapheme.cluster_end`), `bubbles`
  **v2.2.2** (tag) and `vendor/bubbles` **v2.2.2**. `goldens/go.mod` replaces
  both pinned Go modules, so goldens build from the same widget and runtime
  sources the port tracks.
- Ledgers (re-based to the new pin): port **372 `ported` / 1 `partial` / 240
  `skipped`**; source **336 `mapped` / 237 `skipped`** (573 items — v2.1.2 adds no
  exported API); tests **36 `ported` / 1 `partial` / 3 `skipped` / 28 `missing`**
  — the 28 are v2.1.2's new upstream tests, to port with the update.

**Current focus:** port upstream **v2.1.2**, then settle the three
renderer-dependent pending specs and cut the release.

**Next up (in order):**

1. **Port `v2.1.2`** — [plan](bubbletea-v2.1.2-update.md): 24 commits, no
   exported API change. Renderer first (`e4d617e` park the ticker while idle,
   `94d45c8` stale frame on resize, `6b30ecf` view height before the first flush,
   `4853fda` skip unchanged empty/tall views, `8675fd8` Unicode mode on resume),
   then lifecycle (`b9e7454`, `55ba0f6`, `5982a61`, `12b7b4d`, `13fb42d`,
   `56a2fe7`), then exec, logging and the wasip stubs. Port the 28 new upstream
   tests with the behaviour and flip their `go_test_parity.tsv` rows. Sweep
   `src/` for each fix before writing it — this port already has its own
   renderer-deadline and `insert_above` work.
2. **Regenerate every golden once the renderer lands** —
   `cd bubbletea-examples/goldens && python3 generate.py <names>`, reviewing each
   diff. This is the moment `space` and `textarea` may resolve: both differ only
   in redraw strategy and frame count, which is what `e4d617e`/`94d45c8`/
   `4853fda` change. Do not regenerate them before the renderer work — the diff
   would be noise.
3. **Settle the three renderer-dependent spec pendings** — re-run `space` and
   `textarea` after step 2; if they still differ, choose between a tested output
   comparator and keeping them pending with the recorded reason. `focus_blur`
   needs the comparator or an `ultraviolet` note (Go inserts the missing cell
   under IRM, this renderer overwrites; the visible line matches).
4. **`canvas` teatest spec** (optional) — needs the `teatest` dev shard declared
   and `spec/testdata/golden/canvas.golden`; `canvas_parity_spec.cr` already
   covers the example, so this is not on the critical path.
5. **`glamour`** — blocked until a `glamour` Crystal shard exists.
6. **Tag `v2.1.2`** — v2.1.0 was never tagged, and the release number follows the
   pinned baseline. Run `make format`, `make lint`, `make test`,
   `make check-parity`, `make parity-specs`, `make build-examples`, then
   `crystal spec` in `bubbletea-examples` with `lib/bubbletea` on this `HEAD`.

**Recently completed, with the parts that matter later:**
- **RNG**: `bubbletea-examples/src/support/go_rand.cr` replays Go's legacy
  `math/rand` v1 stream (`rngSource`, the 607-word lagged Fibonacci over the MIT
  cooked table) including *both* `n`-reductions (`Shuffle`'s
  multiply-and-reject `int31n`, `Intn`/`Int31n`'s mask-or-modulo). Oracle:
  `goldens/randvectors` → `spec/golden/go_rand.vectors.golden`, compared by
  `spec/go_rand_spec.cr`; proven end to end by `list_fancy H->a`.
- **Examples ported**: `textinputs`, `tui_daemon_combo`, `split_editors`,
  `clickable`, `doom_fire`, `list_fancy` (plus the earlier `pager`,
  `dynamic_textarea`, `file_picker`, `capability`).
- **Capture determinism recipes** — reuse these before inventing another: wrap
  the model so `Init` returns nil and pace every phase more than a frame apart;
  drop timer-driven messages on *both* sides (`tea.WithFilter` +
  `capture.Options.Extra` for the cursor blink in `split_editors`, status-message
  timers in `list_fancy`, the next job command in `tui_daemon_combo`); pin
  wall-clock text in the spec (`doom_fire`'s elapsed footer); send one keystroke
  per phase where a burst coalesces (`split_editors`).
- **Renderer bugs found while porting**: `space`'s example never set its alt
  screen (`.tap(&.alt_screen=(true))` does not call the setter); the renderer stop
  handshake was a buffered send, so a tick in flight could flush after the
  shutdown epilogue — it now waits for the renderer fiber, matching Go's
  unbuffered `rendererDone`. `spec/startup_shutdown_sequences_spec.cr` pins Go's
  exact startup/shutdown bytes (`goldens/quickquit` is the oracle).
- **`Tea::Key#string`** delegates to `ultraviolet` like Go (a lone space is the
  named key `space`, not its text); `spec/key_spec.cr` pins the rule, including
  that a modified key *carrying text* reads as its text.
- **Library hygiene**: `Time.instant` instead of the deprecated
  `Time.monotonic`; the redundant `.not_nil!` idiom is gone from the specs and
  from the nilable state in `list_fancy`/`spinner`/`query_term`.
- **teatest's reports**: `lib_issues/bubbletea.4` was stale (sequences now match
  Go byte for byte) and `.5` misdiagnosed (Go also flushes the capability query
  after the epilogue when a program quits before its first tick).

### Exact pending inventory (4)

`focus_blur` · `space` · `textarea` — each differs from its Go golden only in
renderer *strategy*, with the reason recorded inline in the spec — and
`spec/canvas_spec.cr`, which is opt-in behind `-Dteatest` and needs the
undeclared `teatest` dev shard plus its own fixture.

Why there is no comparator yet: the Go goldens are raw byte captures, so "the
visible frame is identical" needs a screen-level comparison, and **no shard
parses output** — `ultraviolet`'s `TerminalScreen#write` queues bytes *for* the
terminal, and Go's ultraviolet has no output parser either. A replay model was
attempted and dropped: without real terminal wrap semantics it produced wrong
screens. If it is picked up again, unit-test the model first (CR/LF, cursor
motion, `ED`/`EL`/`ECH`/`DCH`/`ICH`, IRM, wide cells) and only then point the
three specs at it.

Green and worth keeping green: every other example, including `pager`,
`textinputs`, `dynamic_textarea`, `file_picker`, `capability`, `list_fancy` and
its `H->a` variant, `tui_daemon_combo`, `split_editors`, `clickable`,
`doom_fire`, `paginator` and `set_terminal_color`.

### Resume in one line

From the repository root run `make format`, `make lint`, `make test`,
`make check-parity`, `make parity-specs`, `make build-examples`, and in
`bubbletea-examples` (with `lib/bubbletea` pinned to this repository's `HEAD`)
`crystal spec` — expect **167 library examples**, **85 example specs, 0 failures,
4 pending** and 6/6 parity gates. Then start at **Next up** item 1 (port
`v2.1.2`).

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
| Test-ledger audit | Re-based | 36 `ported` / 1 `partial` / 3 `skipped` / 28 `missing` (v2.1.2's new upstream tests) |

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
- `make test` — pass (167 examples, 0 failures)
- `make check-parity` — pass (PARITY_DISCOVERY_BACKEND=regex)
- `make parity-specs` — pass (4 examples, 0 failures)
- `make build-examples` — pass after a forced rebuild (36 examples compile
  against this `src/`; the 25 that need the `bubbles` shard are skipped by
  design)
- `bubbletea-examples` `crystal spec` (with `lib/bubbletea` pinned to this
  repository's `HEAD`) — pass, 85 examples, 4 pending, 0 failures
- Ledgers (re-based to `v2.1.2`): port 372 `ported` / 1 `partial` / 240
  `skipped` (example programs live in the submodule); source 336 `mapped` / 237
  `skipped`; tests 36 `ported` / 1 `partial` / 3 `skipped` / 28 `missing`
- Pins: `vendor/bubbletea` `v2.1.2` (`38ddf5f`, previous `v2.1.0` `f9df43c`),
  `vendor/bubbles` `v2.2.2`, `ultraviolet` `1.1.11`, `ansi` `bd66c99`. The port
  itself is still v2.1.0 behaviour; see the
  [update plan](bubbletea-v2.1.2-update.md)
- Fixtures: `spec/parity/v2_control_sequences_spec.cr` is re-derived from Go and
  verified against the pinned sources, `spec/startup_shutdown_sequences_spec.cr`
  pins Go's exact startup/shutdown bytes for a fast-quit program, and the example
  goldens are produced by `bubbletea-examples/goldens` (`generate.py`).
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

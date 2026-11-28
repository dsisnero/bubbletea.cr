# Changelog

All notable user-facing changes to this project will be documented in this file.

Changes are grouped by release date and category. Only user-facing changes are included — internal refactors, test updates, and CI changes are omitted.

## [2.2.0] — 2026-11-28 — Upstream parity (v2.2.0)

Upstream Go bubbletea v2.1.2 → v2.2.0. One feature and a set of robustness
fixes; only two exported declarations were added (`ProgramResume` and
`View#program_resume`).

### Added

- **Program Resume Protocol (OSC 7577).** `View#program_resume` tells the
  terminal how to bring the program back after the terminal restarts, including
  the state to resume from. `Tea::ProgramResume` (from `ansi`) carries the
  command and working directory; a terminal that supports the protocol sets
  `OSC7577_TOKEN`, and nothing is reported without it. The record is updated
  when it changes, cleared with `nil` (or when the command cannot be reported),
  kept when the program exits, and reported again after a suspend or `exec`.
  While it is set, commands started with `ExecProcess` lose the token so they
  cannot take the program's place. New example: `examples/program-resume`.

### Changed

- `Program#run` returns the first error writing to the output (terminal writes,
  frame flushes, printed lines, the final flush/close) instead of losing it; the
  queued bytes are kept so nothing is silently dropped
- Lines printed above the view are drawn after the view the program just
  returned, so they land above what is on screen, and a view that leaves the
  alternate screen leaves it first; a view that enters it is still drawn after
  the lines
- Replies to terminal queries are read before the terminal is handed back, so a
  shell or an `exec`ed process does not receive them as typed input
- Cancelled input is cleaned up by the program: the reader is closed once, only
  after its loop has finished (bounded at 500 ms), and the loop no longer reads
  per-run state from the program
- SIGINT and SIGTERM stay subscribed until `run` returns, after the terminal is
  restored, so a second signal during shutdown is caught instead of killing the
  process before the terminal is restored
- Foreground, background and cursor colors are compared by value, so the same
  color never redraws the view and a reset still resets it

### Fixed

- An exception raised by the renderer inside the frame ticker is recovered:
  the terminal is restored and `run` returns the panic instead of the process
  dying
- `Bubbletea::VERSION` reports `2.2.0`

### Notes

- Dependencies: `ansi` must carry OSC 7577 (latest `main`, `e1d4aff`) and
  `ultraviolet` `1.1.12` for Device Attributes replies; the registry has no
  tagged `ansi` release, so consumers resolve it from `main`.
- Divergences: the cancel-reader white-box tests and the uncomparable-color test
  are Go-internal and stay out of the spec suite; a canceled input returns
  `ProgramKilledError` without Go's joined `context.Canceled`, because
  `ExecutionContext` carries no error value.
- Example captures whose frames raced the ticker were re-paced (one event per
  phase, 150 ms apart) so the golden set regenerates reproducibly from the
  v2.2.0 pin. `textarea`, `space` and `query_term` keep their documented
  exceptions.

## [2.1.2] — 2026-11-28 — Upstream parity (v2.1.2)

Upstream Go bubbletea v2.1.0 → v2.1.2. A behaviour release: no exported API was
added or removed.

### Changed

- The frame ticker parks while the view is unchanged, so an idle program stops
  repainting on every frame interval and wakes when something changes
- The renderer skips redraws when the view is unchanged, including empty and
  tall views, and no longer emits a stale frame when the terminal is resized
- Lines printed above the view keep their exact width: the height used before
  the first flush and the active width method now agree, and the line is erased
  before it is written
- Unicode mode is restored when the renderer resumes, so alt-screen toggles keep
  measuring grapheme clusters with the configured width method
- `Program#run` may be called again after the program has exited, and
  `Program#quit` before `run` starts is a no-op instead of queueing a message
  the program is about to need
- Resize reports with implausible dimensions are ignored instead of resizing
  the view
- `exec` clears the view before releasing the terminal
- `TEA_TRACE` writes go through a file logger that is closed when the run ends,
  and later writes are dropped instead of raising

### Fixed

- Terminal state is restored after an exception raised while running a `Batch`
  or `Sequence` command, when initialization fails, and on `run`'s error paths
- The input TTY files a run opens are closed when it returns, the cancel reader
  replaced by `restore_terminal` is closed, and a terminal wait with no input
  no longer blocks
- Printing after the program exits no longer blocks
- `kill` issued during startup stops the program instead of racing `run`
- `Bubbletea::VERSION` reports `2.1.2`; it had been left at `2.0.1`

### Notes

- `Program#send` before `run` delivers the message without blocking: Crystal's
  channel is buffered where Go's is unbuffered. Delivery — the part the
  lifecycle behaviour depends on — matches.

## [2.1.0] — 2026-10-19 — Upstream parity (v2.1.0)

Upstream Go bubbletea v2.0.10 → v2.1.0.

### Added

- `View#program_status` — Program Status Protocol (OSC 7501) reporting: idle,
  working, done, blocked, error, and clear, with record ids, blocked kinds,
  progress, title, and message
- `Tea.request_program_status_support` / `ProgramStatusSupportMsg` — optional
  support detection; a terminal reply reaches `Update` as
  `ProgramStatusSupportMsg`
- `Program#fallback_dimensions` — uses `COLUMNS`/`LINES` from the program
  environment, then the process environment, then 80x24 when the tty reports a
  non-positive size

### Changed

- Non-tty programs keep their configured dimensions (0x0 by default) instead
  of assuming 80x24
- Signal delivery is skipped once shutdown has started

### Fixed

- Asking the terminal for program-status support no longer delivers a
  `ProgramStatusSupportMsg` that the terminal never sent, and a support reply
  no longer re-sends the OSC 7501 query. The query travels as the internal
  `RequestProgramStatusSupportMsg`, mirroring Go's unexported
  `programStatusSupportMsg`.
- Messages sent between `new_program` and `Program#run` are delivered instead
  of dropped: the event loop keeps the message and command channels the program
  builds, matching Go's blocking `Send`.
- The renderer flushes on Go's fixed frame schedule. Sleeping the frame interval
  and then doing the work pushed every repaint back by the work time (~16.7ms
  became ~22-25ms), which changed how many frames animated views emitted.

### Notes

- OSC 7501 types and encoding come from the `ansi` shard, and support replies
  are decoded by `ultraviolet` into `ProgramStatusSupportEvent` (the early
  raw-OSC fallback was retired once that release shipped).

## [2.0.10] — 2026-10-19 — Upstream parity (v2.0.10)

Upstream Go bubbletea v2.0.9 → v2.0.10 (1 behavioral fix; Go 1.26 bump).

### Added

- `Tea.request_cursor_position` / `RequestCursorPositionMsg` — cursor position
  query now flows through the event loop instead of only the direct-print
  `Screen.request_cursor_position` helper

### Fixed

- Terminal queries are skipped when input is disabled, so replies can no longer
  leak into the shell after exit (upstream PR #1801, gum#1118). Covers clipboard
  reads, background/foreground/cursor color, terminal version, termcap, cursor
  position, and the startup synchronized-output probe.

## [2.0.9] — 2026-10-19 — Upstream parity (v2.0.9)

Upstream Go bubbletea v2.0.8 → v2.0.9 (12 commits; renderer fixes).

### Added

- `CursedRenderer#no_input=` — suppresses keyboard enhancement output and
  queries when input is disabled, so terminal responses cannot leak into the
  shell

### Changed

- `CursedRenderer` — pushes/pops the Kitty keyboard stack on start/stop and
  screen switches, and updates flags in place when only the flags change
  (upstream PR #1750)
- `ProgressBarState#string` — returns `"Unknown"` for out-of-range values
  instead of a raw number (upstream PR #1748)
- `CursedRenderer#reset` — keeps the last view so stop/start can re-push the
  keyboard stack entry

### Fixed

- `CursedRenderer#close` — no longer deadlocks by re-entering the non-reentrant
  renderer mutex
- `CursedRenderer#resize` / `#clear_screen` — a pending erase forces a full
  redraw (upstream PR #1755)

## [2.0.8] — 2026-07-27 — Upstream parity (v2.0.8)

Upstream Go bubbletea v2.0.6 → v2.0.8 (2 files, +6/-4 lines).

### Added

- `vendor/bubbles` submodule at charmbracelet/bubbles v2.1.1

### Fixed

- `CursedRenderer#on_mouse` — mutex-protect `@last_view` access to prevent data race (upstream PR #1691)
- `Program#restore_terminal` — skip `init_input_reader` when input is nil, matching upstream guard (upstream PR #1680)

## [2.0.6] — 2026-05-27 — Upstream parity (v2.0.6)

Upstream Go bubbletea v2.0.0 → v2.0.6 (4 files, +82/-17 lines).

### Added

- `KeyboardEnhancementsMsg#supports_alternate_keys?` — reports alternate key support
- `KeyboardEnhancementsMsg#supports_all_keys_as_escape_codes?` — reports all-keys-as-escapes support
- `KeyboardEnhancementsMsg#supports_associated_text?` — reports associated text support
- `CursedRenderer#keyboard_enhancements_flags` — flag-to-ANSI bitmask helper

### Changed

- `CursedRenderer#set_optimizations` — conditional tab stops based on `hard_tabs`
- `CursedRenderer#reset` — conditional tab stops based on `hard_tabs`
- `CursedRenderer#flush` — restores tab stops when `starting` and `hard_tabs`
- `Program#Run` — checks `STDIN#tty?` before opening TTY (matching upstream)
- `Program#Run` — conditional `mapNl` optimization for non-Windows with no PTY
- `convert_uv_enhancements` — fixed per-flag mapping using `contains?` instead of incorrect `supports_key_disambiguation?`→`report_alternate_keys`

### Fixed

- `TTY#suspend_process` — `ensure Signal::CONT.reset` to prevent channel leak
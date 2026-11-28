---
upstream_repo: "github.com/charmbracelet/bubbletea"
pinned_revision: "f510168f189558d57c36ea990c4509c7ba9778f1"
import_mode: "submodule"
upstream_submodule_path: "vendor/bubbletea"
language: go
crystal_target: "src/"
inventory_dir: "plans/inventory/"
---

# Porting Parity — bubbletea.cr

## Source of Truth

- **Upstream**: `github.com/charmbracelet/bubbletea` at `v2.2.0`
- **Revision**: `f510168f189558d57c36ea990c4509c7ba9778f1`
- **Path**: `vendor/bubbletea`
- **Previous baseline**: `v2.1.2` (`38ddf5f`) — what the port, the goldens and
  the released shard implement ([v2.2.0 update plan](bubbletea-v2.2.0-update.md))

## Where we are

**Pin: `v2.2.0` (`f510168`), bumped 2026-11-28. Port: `v2.1.2` + part of
`v2.2.0`.** The submodule and all three ledgers track the new pin; the Crystal
port has landed `7ab4335` (colors compared by value, renderer-tick panic
recovery), `7dd9c4c` (signal traps through shutdown), `bc55190` (input cleanup owner) and
`9c65983` (write errors from `Run`), `b681f23` (`insertAbove` flush) and
`585149e` (query drain), the rest of `v2.2.0` is still `missing`, and the example goldens and the released shard are `v2.1.2`:
[update plan](bubbletea-v2.2.0-update.md) ·
[declaration delta](inventory/v2.2.0_delta_symbols.tsv).

**Recently completed:** the whole **`v2.1.2` port** (all 24 upstream commits, 28
new upstream tests), a full golden regeneration against the previous pin, and the
**`v2.1.2` release, tagged 2026-11-28**. Every example file has a parity spec
and a Go golden, `glamour` excepted (it needs a shard); the library suite is
**195 examples**, and the submodule suite is **87 examples, 0 failures,
4 pending**.

**Baselines.** Upstream pin and ledgers are **v2.2.0** (`f510168`); the port, the
goldens and the release are **v2.1.2** (`38ddf5f`). The v2.2.0 ledger rows are
backlog (`missing`/`skipped`), not drift.

- Dependencies: `ultraviolet` **1.1.11**, `ansi` **`e1d4aff`** (it carries the
  Program Resume Protocol, OSC 7577; 1.1.9 moved the grapheme splitter into
  `ansi`, so both of Go's segmentation modes go through
  `Ansi::Grapheme.cluster_end`), `bubbles` **v2.2.2** (tag) and `vendor/bubbles`
  **v2.2.2**. `goldens/go.mod` replaces both pinned Go modules, so goldens build
  from the same widget and runtime sources the port tracks.
- Ledgers (all three re-based to `v2.2.0` on 2026-11-28): port **372 `ported` /
  1 `partial` / 243 `skipped` / 1 `missing`**; source **336 `mapped` /
  240 `skipped` / 1 `missing`** (577 items); tests **78 `ported` / 3 `partial` /
  8 `skipped` / 3 `missing`**. The `missing` rows are exactly the v2.2.0
  backlog still open: `ProgramResume` (3 example rows are `skipped` as usual) and
  the 3 upstream tests not yet ported.

**Current focus:** port `v2.2.0` in release order — `7ab4335`, `7dd9c4c`,
`bc55190`, `9c65983`, `b681f23` and `585149e` have landed, next is `bb45cb6`
(the Program Resume Protocol, OSC 7577).

**Next up (in order):**

1. ~~**`ansi` OSC 7577**~~ — **done**: the local shard pin is `e1d4aff`, which
   carries `Ansi::ProgramResume`, `Ansi.set_program_resume`,
   `Ansi.clear_program_resume` and `Ansi::ProgramResumeTokenEnv` (the lockfile is
   gitignored, so this is a dependency state, not a tracked diff).
2. **Behaviour commits, in release order** — `7ab4335` (done: colours compared by
   value and renderer-tick panic recovery), `7dd9c4c` (done: signal traps stay
   installed through shutdown), `bc55190` (done: `shutdown_input` owns the
   cancel reader), `9c65983` (done: write errors surface from `Run`),
   `b681f23` (done: `insertAbove` flushes the queued view), `585149e` (done:
   query replies are drained before release); then `bb45cb6` (resume protocol).
3. **`examples/program-resume`** — Crystal example + parity spec + golden; it is
   the first example gated on an environment token (`OSC7577_TOKEN`), so the
   capture has to pin both "supported" and "not supported".
4. **Regenerate goldens and fixtures** — the renderer commits move when a queued
   view is drawn relative to printed lines, so re-run the whole set twice; then
   re-derive `v2_control_sequences_spec.cr` and
   `startup_shutdown_sequences_spec.cr` if the query stream moved.
5. **Flip the new ledger rows and release** — 1 port row, 1 source row and 24
   test rows; then `v2.2.0` once steps 1–4 are green.

**Optional coverage (after v2.2.0):**

1. **`canvas` teatest spec** — needs the `teatest` dev shard declared
   and its golden fixture; `canvas_parity_spec.cr` already covers the example, so
   this is not on the critical path. `spec/testdata/golden` is the wrong location
   for this spec: `Golden.require_equal("golden/canvas", …)` resolves against the
   shard's configured dir, and `spec/golden/canvas.golden` is the file it wants
   (the existing `spec/golden/canvas.go.golden` is the Go byte capture).
2. **`glamour`** — blocked until a `glamour` Crystal shard exists.
3. **Re-open the three spec pendings only with a comparator** — `space`,
   `textarea` and `focus_blur` stay `pending` with their recorded reasons until a
   shard can parse renderer output; a screen-level comparator must be unit-tested
   first (CR/LF, cursor motion, `ED`/`EL`/`ECH`/`DCH`/`ICH`, IRM, wide cells).

**Recently completed, with the parts that matter later:**
- **`tree` and `viewport` oracles** — the two port-only examples had no golden.
  Their harness packages now carry checked-in `model.go` files that rebuild the
  same widget models on the pinned `vendor/bubbles` sources, so the oracle is
  upstream behaviour rather than a snapshot of this port; `generate.py` skips
  re-materialisation when the upstream directory is absent and refuses to run
  without the model. Both match byte for byte (590 and 1390 bytes).
- **Golden reproducibility** — all 67 TUI goldens regenerate through
  `goldens/generate.py`, verified by running the whole set twice. `tabs` and
  `table_arrows_esc` needed `CAPTURE_ALIASES` (their goldens are not named after
  the harness); `pipe_no_input` is an explicit exception (the example's no-stdin
  message, not a TUI capture).
- **`table` fixture repaired** — the capture pinned a header-only box because the
  spec's model omitted `with_width` where upstream passes `WithWidth(42)`, which
  also made the arrows/esc golden byte-identical to the plain one. With the width
  restored the two goldens differ (`table` 784 bytes with the five rows,
  `table_arrows_esc` 878), and the port matches both.
- **v2.1.2 port** — renderer parking (`e4d617e`), the redraw decisions
  (`94d45c8`, `6b30ecf`, `4853fda`, `df137de`, `bd09ae6`), Unicode-mode resume
  (`8675fd8`), the lifecycle and terminal-restore fixes, exec's `clearView`
  (`9806b0c`), `TEA_TRACE` through a Crystal `Tea::FileLogger` (`18d6fa3`), and
  `isPlausibleWindowSize` (`9c6c325`). `73b79b3` (WASI stubs) and `b3b8f98`
  (Go-test-only frame stabilisation) needed no Crystal work.
- **Goldens regenerated** against the v2.1.2 tree: six changed, all through
  `insertAbove` (view height before the first flush, erase-before-write), plus
  `paginator` losing the repeated identical frames the parked renderer skips.
  `query_term`'s spec now compares the three startup messages as a set: Go sends
  them from separate goroutines, so their order is not a parity property.
  Regenerating everything twice changes only `textarea`, which Go itself cannot
  reproduce.
- **RNG**: `bubbletea-examples/src/support/go_rand.cr` replays Go's legacy
  `math/rand` v1 stream (`rngSource`, the 607-word lagged Fibonacci over the MIT
  cooked table) including *both* `n`-reductions (`Shuffle`'s
  multiply-and-reject `int31n`, `Intn`/`Int31n`'s mask-or-modulo). Oracle:
  `goldens/randvectors` → `spec/golden/go_rand.vectors.golden`, compared by
  `spec/go_rand_spec.cr`; proven end to end by `list_fancy H->a`.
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
  exact startup/shutdown bytes (`goldens/quickquit` is the oracle, unchanged in
  v2.1.2).
- **`Tea::Key#string`** delegates to `ultraviolet` like Go (a lone space is the
  named key `space`, not its text); `spec/key_spec.cr` pins the rule, including
  that a modified key *carrying text* reads as its text.

### Exact pending inventory (4)

`focus_blur` · `space` · `textarea` — each differs from its Go golden only in
renderer *strategy* or in how many frames land in the capture window, with the
reason recorded inline in the spec. Measured on 2026-11-25: `textarea`'s Go
capture is not reproducible (three runs, three streams), so no fixture can pin
it; `space`'s Go capture **is** reproducible (five runs, one stream, identical to
the committed golden), but this port's capture is timing-dependent (6879 bytes,
then 5525, then 5525) and its diff strategy still differs, so it stays pending on
the strategy difference rather than on instability. Also pending:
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

### The two port-only examples now have Go oracles

`tree` and `viewport` have no upstream counterpart — `vendor/bubbletea/examples/`
has no such directories — so `generate.py` has nothing to materialise for them.
Instead each harness package (`goldens/tree`, `goldens/viewport`) carries a
**checked-in `model.go`** that rebuilds the same widget model the Crystal example
builds, on the pinned `vendor/bubbles` sources; `generate.py` skips
re-materialisation when the upstream directory is absent and refuses to run if
the checked-in model is missing. The oracle is therefore upstream widget
behaviour, not a snapshot of this port, and both examples match it byte for byte
(`tree` 590 bytes, `viewport` 1390 bytes, stable across repeated runs).

Green and worth keeping green: every other example, including `pager`,
`textinputs`, `dynamic_textarea`, `file_picker`, `capability`, `list_fancy` and
its `H->a` variant, `tui_daemon_combo`, `split_editors`, `clickable`,
`doom_fire`, `paginator`, `set_terminal_color`, and the port-only `tree` and
`viewport`.

### Resume in one line

From the repository root run `make format`, `make lint`, `make test`,
`make check-parity`, `make parity-specs`, `make build-examples`, and in
`bubbletea-examples` (with `lib/bubbletea` synced to this repository's `HEAD`)
`crystal spec` — expect **195 library examples**, **87 example specs, 0 failures,
4 pending** and every parity gate green. The pin is ahead of the port
(`v2.2.0` vs `v2.1.2`), so start at **Next up** item 1 in
[the v2.2.0 update plan](bubbletea-v2.2.0-update.md).

### Known shard bugs (fixed outside this repository)

`lib/` is patched and released separately, so these are written up in
`shards_issues/<shard>.<n>.md` — with a minimal Crystal-only repro, the Go
reference behaviour, root cause at `file:line` and a suggested fix — rather than
fixed in place. Update the file when a fix lands, flip the spec, and rename it
to `<shard>.<n>.fixed.md` so the directory shows at a glance what is still open.

- **`shards_issues/bubbles.1.fixed.md` — FIXED in `bubbles` `v2.2.2`.**
  `Viewport.parseMatches` desynced on any non-ASCII content, so search
  highlights were dropped or misplaced (the port advanced a `String` by
  characters where Go advances bytes). It is now `remaining.byte_slice(...)`, and
  `spec/pager_parity_spec.cr` is back to `it` and green (1795-byte golden).
- **`shards_issues/ultraviolet.2.md` — fixed on `main`, waiting for a tag.**
  ultraviolet `main` at `4ef23e0` delivers DA1/DA2 replies as single events
  (`event.is_a?(MultiEvent)`), but the newest tag is `v1.1.11`, which predates
  it, and a `commit:`/`branch:` pin cannot satisfy `lipgloss`'s `ultraviolet
  (*)` (see [ultraviolet.1](ultraviolet.1.md)). ultraviolet's `EventSingle`
  includes `Array(Int32)` for Device Attributes replies, but `EventScanner`
  treats every `Array` as a batch and casts it to `Array(EventSingle)`, so a
  DA1/DA2 answer raises `TypeCastError` and the stream dies. `bubbletea.cr`
  works around it in `drain_query_replies` (match `CSI ? params c` in the raw
  bytes); the workaround goes away once the shard is fixed.
- **`shards_issues/lipgloss.1.md`** — `Style#render` converts indexed colours to
  RGB under the `TrueColor` profile, so `Color("240")` renders `38;2;88;88;88`
  where Go renders `38;5;240`. Invisible under `NoTTY` captures; it changes bytes
  wherever a colour profile is active. **Shipped in lipgloss `2.1.1`** — verified
  from `../bubbles` on that version (`Color("240")` → `38;5;240`, `Color("2")` →
  `\e[42m`). The file stays open here only because this repo and
  `bubbletea-examples` still resolve `2.0.1` / `2.0.4`; rename it once either pin
  moves and its suite is green.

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
| Upstream v2.1.2 upgrade | Complete, released `v2.1.2` | [Plan](bubbletea-v2.1.2-update.md) |
| Upstream v2.2.0 upgrade | In progress (6 of 8 commits) | [Plan](bubbletea-v2.2.0-update.md) — pin and ledgers re-based; `ansi` already carries OSC 7577 |
| Program Status Protocol | Complete | OSC 7501 types/encoder from `ansi`, replies typed by `ultraviolet` |
| Program Resume Protocol | Missing (v2.2.0 backlog) | OSC 7577; the `ansi` side is available (`Ansi::ProgramResume`), the `tea` side is `bb45cb6` |
| Example parity | 65 of 65 files, all with a Go golden | Every example file has a Crystal port, a parity spec and a Go golden, except `glamour`, which is blocked on its shard. Goldens are generated from the pinned Go sources by `bubbletea-examples/goldens`, with `vendor/bubbles` replaced in; the two port-only examples (`tree`, `viewport`) use checked-in Go models so their oracle is upstream widget behaviour. Examples whose frames contain random draws replay Go's `math/rand` stream through `src/support/go_rand.cr`. `examples/program-resume` exists upstream as of v2.2.0 and has no port yet |
| Lint baseline | Complete | `make lint` — 0 findings |
| Test-ledger audit | v2.2.0 backlog open | 78 `ported` / 3 `partial` / 8 `skipped` / 3 `missing` (the 3 are the resume tests) |

### Last known state (2026-11-28)

- Pin bump (2026-11-28): `vendor/bubbletea` moved `v2.1.2` → `v2.2.0`
  (`f510168`), all three ledgers were re-based (headers + the v2.2.0 backlog
  rows), and `plans/inventory/v2.2.0_delta_symbols.tsv` was generated. Gates on
  the bump alone: `make format`, `make lint` (18 files, 0 findings), `make test`
  (195 examples), `make check-parity` (577 port items, 577 API items, 92 tests,
  `PARITY_DISCOVERY_BACKEND=regex`). No Crystal source changed, so the goldens
  and the example suite are untouched.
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
- Release: `shard.yml` version `2.1.2`, `Bubbletea::VERSION` `2.1.2` (it had
  been left at `2.0.1`), a `[2.1.2]` changelog entry dated 2026-11-28, and the
  annotated tag `v2.1.2` (2026-11-28), created after the verification checklist
  below passed. `v2.1.0` was never tagged; earlier tags are `v2.0.1`, `v2.0.6`,
  `v2.0.8`. The tag is local — pushing it is a separate, explicit step.
- The verification pass run before tagging (2026-11-28): `make format`,
  `make lint`, `make test` (195), `make check-parity`, `make parity-specs` (4),
  `make verify-parity-skill`, `make build-examples` from an empty
  `temp/examples` (65/65 sources), `bubbletea-examples` `crystal spec` on this
  `HEAD` (87 examples, 4 pending), a `goldens/generate.py` re-run of `simple`,
  `paginator`, `tabs`, `table_arrows_esc` and `list_fancy_h_a` (the last twice —
  the RNG-driven one), all byte-identical to the committed goldens, and
  `git submodule status` reporting `vendor/bubbletea` `v2.1.2`, `vendor/bubbles`
  `v2.2.2`, examples `58db883`.
- `make format` — pass (target now scoped to `src spec`; the submodule's `lib/`
  made the previous unscoped run check vendored shards)
- `make lint` — pass (18 files, 0 findings)
- `make test` — pass (195 examples, 0 failures)
- `make check-parity` — pass (PARITY_DISCOVERY_BACKEND=regex)
- `make parity-specs` — pass (4 examples, 0 failures)
- `make build-examples` — pass after a forced rebuild from an empty
  `temp/examples` (all 65 example sources compile against this `src/`, none
  skipped; `bubbles` is a development dependency pinned to the
  `v2.2.2` tag, and the target puts `src/` first on `CRYSTAL_PATH` so the
  published `lib/bubbletea` copy cannot shadow the working tree)
- `bubbletea-examples` `crystal spec` (with `lib/bubbletea` synced to this
  repository's `HEAD`) — pass, 87 examples, 4 pending, 0 failures
- Ledgers (re-based to `v2.2.0`): port 372 `ported` / 1 `partial` / 243
  `skipped` / 1 `missing` (example programs live in the submodule; the `missing`
  row is `ProgramResume`); source 336 `mapped` / 240 `skipped` / 1 `missing`;
  tests 78 `ported` / 3 `partial` / 8 `skipped` / 3 `missing`
- Pins: `vendor/bubbletea` `v2.2.0` (`f510168`, previous `v2.1.2` `38ddf5f`),
  `vendor/bubbles` `v2.2.2`, `ultraviolet` `1.1.11`, `ansi` `e1d4aff` (local
  lockfile; it carries OSC 7577). The port implements v2.1.2 plus the v2.2.0
  commits landed so far; see the [v2.2.0 update plan](bubbletea-v2.2.0-update.md)
  for what is left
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
- All 67 TUI goldens now regenerate through that one entry point (verified by
  running the whole set twice). Three needed mapping, because a spec may read a
  golden that is not `<name>.go.golden` or a harness may take an argument:
  `tabs` writes `tabs_arrows.go.golden`, `table_arrows_esc` runs
  `go run ./table arrows`, and `pipe_no_input.go.golden` stays an explicit
  exception (it is the example's own no-stdin message, not a TUI capture).
  Two known nondeterminism sources: `textarea` differs on every Go run, and
  `file_picker`'s first frame can flip to "Bummer. No Files Found." under load
  (the picker races its directory read against the first render) — it
  reproduced the committed bytes on five consecutive runs, and its spec passed
  five times, but the race is real.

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
| `go_port_inventory.tsv` | 372 (+1 partial) | 240 skipped | 613 |
| `go_source_parity.tsv` | 336 | 237 | 573 |
| `go_test_parity.tsv` | 68 | 0 (+3 skipped) | 68 |

- "Missing" items in port_inventory are mostly test/examples/tutorials — not API-level targets.
- Source parity "missing" items are test APIs, example files, and tutorial code that don't have direct Crystal source equivalents.
- `go_test_parity.tsv` (68 rows) has no `missing` rows. Three are `skipped`
  (the Go-goroutine-specific signal test and the two upstream example tests that
  are commented out), three are `partial` (`TestLogToFile` and the two v2.1.2
  divergences recorded in the [update plan](bubbletea-v2.1.2-update.md)), and the
  rest are `ported` with a Crystal spec reference.

## Known Divergences

| Go Source | Crystal Treatment | Rationale |
|-----------|-------------------|-----------|
| `signals_unix.go`, `signals_windows.go` | Absorbed into `src/tea.cr` via Crystal `Signal` module | Crystal's signal handling is idiomatic and equivalent |
| `termios_bsd.go`, `termios_other.go`, `termios_unix.go`, `termios_windows.go` | Delegated to `ultraviolet` shard | Ultraviolet provides equivalent terminal raw-mode and size APIs |
| `tty_windows.go` | Not ported (Crystal's Windows TTY is OS-level) | Handled by ultraviolet on Windows |
| `logging.go` default-logger wiring | `log_to_file` opens the file; `log_to_file_with` configures a caller-supplied `LogOptionsSetter` | Crystal has no settable process-wide logger, so Go's `log.SetOutput` / `log.SetPrefix` have no global target; callers wire their own logger |
| Go signal-goroutine shutdown fix | Guarded detached fibers in `src/tea.cr` | Crystal traps already run off-fiber; no blocking shutdown path to fix |
| `tea.go` message channel (`make(chan Msg)`, unbuffered) | `Channel(Msg).new(1000)` | Crystal fibers have no goroutine preemption, so a bounded buffer keeps `Send` non-blocking; a message sent before `Run` is still delivered, it just does not wait for the loop |
| `tea.go` trace logger (`log.New(f, ...)` + `Writer()`) | `Tea::FileLogger` over the opened file | Crystal has no `log.Logger`; `TEA_TRACE` still opens a per-run file, wires it into the renderer and closes it when `Run` returns |
| `cancelreader` resource release (epoll fd) | `init_input_reader` still closes the replaced reader, but `ultraviolet`'s `CancelReader` owns no descriptor (it flips `O_NONBLOCK` on the wrapped IO) | The Go descriptor leak is structurally absent; closing keeps the flag-restore behaviour identical |
| `wasip1`/`wasip2` input and signal stubs | Not ported | The shard has no WASI target; its `flag?(:unix)` / `flag?(:win32)` guards cover the supported platforms |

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

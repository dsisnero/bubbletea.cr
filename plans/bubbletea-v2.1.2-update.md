# bubbletea.cr — v2.1.0 → v2.1.2 Update Plan

**Upstream:** `github.com/charmbracelet/bubbletea`
**Current pinned (baseline):** `38ddf5f` (v2.1.2, fetched 2026-11-24)
**Previous pinned:** `f9df43c` (v2.1.0) — the baseline every golden, ledger row and
parity fixture in this repository was derived from
**Submodule:** `vendor/bubbletea`
**Parent plan:** [plans/parity.md](parity.md)
**Delta report:** [plans/inventory/v2.1.2_delta_symbols.tsv](inventory/v2.1.2_delta_symbols.tsv)

---

## Status

**Complete (2026-11-25).** All 24 commits are ported in release order and the
goldens were regenerated against the new pin, so the port, the goldens and the
vendored reference are all v2.1.2. The 28 new upstream tests are ported (26
`ported`, 2 `partial` — see below); the test ledger has no `missing` rows.

Three commits needed no Crystal work:

- `73b79b3` (WASI input/signal stubs) — the port has no WASI target; the
  platform guards it already carries (`flag?(:unix)` / `flag?(:win32)`) cover
  the supported platforms.
- `b3b8f98` (test-only golden stabilisation: `WithFPS(1)` in `TestViewModel`) —
  the port's equivalent golden is `spec/parity/v2_control_sequences_spec.cr`,
  which pins bytes instead of counting frames.
- `df137de`/`bd09ae6`/`4853fda` landed together in the renderer commit.

Ported commits, by order:

| Upstream | Where |
| -------- | ----- |
| `e4d617e` | `port: park the frame ticker while the renderer is idle` |
| `94d45c8`, `6b30ecf`, `4853fda`, `df137de`, `bd09ae6`, `8675fd8` | `port: renderer redraw decisions from v2.1.2` |
| `9c6c325`, `b9e7454`, `5982a61`, `55ba0f6`, `12b7b4d`, `13fb42d`, `56a2fe7`, `1b8005f`, `f3d74b7`, `9806b0c`, `7a446b7`, `18d6fa3`, `418cada` | `port: program lifecycle and terminal state from v2.1.2` |

Two ledger rows are `partial`, with the divergence recorded inline:

- `TestProgramSendBeforeRunStillWaits` — Crystal's message channel is buffered,
  so `Send` before `Run` does not block. The message is still delivered, which
  is the half the other lifecycle tests depend on.
- `TestReleaseRestoreTerminalClosesCancelReader` — ultraviolet's `CancelReader`
  owns no descriptor (it flips `O_NONBLOCK` on the wrapped IO and restores it in
  `close`), so Go's epoll leak does not exist here. The port still closes the
  replaced reader; the spec guards descriptor count over the whole
  release/restore cycle.

### What the golden regeneration showed

Six goldens changed, all through `insertAbove`: the view-height fix before the
first flush (`6b30ecf`) shrinks the cursor-down/up counts to the real view
height, and erasing before writing the line (`bd09ae6`) moves `ESC[K` ahead of
the text. `paginator` additionally lost the identical repeated frames the parked
renderer now skips. `query_term` exposed a pre-existing flaw in its golden: Go
sends `ColorProfileMsg`, `WindowSizeMsg` and `EnvMsg` from three goroutines, so
their relative order is not deterministic (five captures produced three
orders) — the spec now compares those three lines as a set and everything else
byte for byte. `textarea` remains the only golden that is not reproducible by
its own harness (10 Go runs gave 10 distinct streams), which is why its spec
stays pending.

Two things this plan exists to make explicit:

1. **What we were on.** `f9df43c` (v2.1.0), recorded above and in git history;
   `git -C vendor/bubbletea diff v2.1.0..v2.1.2` is the whole difference.
2. **What moves with the pin.** The generated manifests are baseline-scoped
   (`# baseline=` header in each `plans/inventory/go_*.tsv`), goldens must be
   reproducible by their own harness from the pinned tree, and the v2
   control-sequence fixture was re-derived against the previous pin. Those are
   re-derived as part of this plan, not appended across versions.

## Release scope

24 commits, 1490 insertions / 52 deletions across 19 files. No exported API was
added or removed — `go_source_parity.tsv` is unchanged at 573 items — so this is
a behaviour release: renderer scheduling, program lifecycle, and terminal
state restoration.

| Upstream commit | Change | Crystal target |
| --------------- | ------ | -------------- |
| `9c6c325` (#1887) | Ignore implausible terminal resize reports (`isPlausibleWindowSize`) | `src/tea/screen.cr` or `src/tea.cr` (new guard) |
| `e4d617e` (#1832) | Stop the frame ticker while nothing changes ("park" the renderer) | `src/tea.cr` `start_renderer`, `src/tea/cursed_renderer.cr` |
| `5982a61` (#1774) | Data race between `Kill()` and `Run()` | `src/tea.cr` |
| `55ba0f6` (#1890) | Allow `Program.Run` again after the program exited | `src/tea.cr` |
| `bd09ae6` (#1888) | Preserve exact-width lines printed above the view | `src/tea/cursed_renderer.cr` `insert_above` |
| `b3b8f98` (#1752) | Stabilise view-model golden output (test-only) | specs only |
| `418cada` (#1759) | Preserve Unicode prefix spacing in logging | `src/tea/logging.cr` |
| `7a446b7` (#1758) | Avoid blocking prints after program exit | `src/tea.cr` `insert_above` path |
| `9806b0c` (#1762) | `exec`: clear the view before releasing the terminal | `src/tea/exec.cr`, `src/tea.cr` |
| `73b79b3` (#1767) | Input/signal stubs for `wasip1`/`wasip2` | `src/tea/tty.cr` (platform guards) |
| `f3d74b7` (#1818) | Restore terminal state after panics in `Batch`/`Sequence` | `src/tea/commands.cr`, `src/tea.cr` |
| `56a2fe7` (#1821) | Close the replaced cancel reader on `RestoreTerminal` | `src/tea/tty.cr` |
| `12b7b4d` (#1854) | Restore terminal state on `Run` error paths | `src/tea.cr` |
| `13fb42d` (#1855) | Close the TTY files opened for input when `Run` returns | `src/tea/tty.cr` |
| `b9e7454` (#1840) | `Quit` is a no-op before `Run` starts | `src/tea.cr` |
| `df137de` (#1861) | Measure `insertAbove` lines with the active width method | `src/tea/cursed_renderer.cr` |
| `1b8005f` (#1829) | Avoid a terminal wait without input | `src/tea/tty.cr` |
| `18d6fa3` (#1844) | Close the trace file after `Run` | `src/tea/logging.cr` |
| `94d45c8` (#1856) | Prevent emitting a stale frame on resize | `src/tea/cursed_renderer.cr` (`resize`) |
| `6b30ecf` (#1766) | Use the view height before the first flush | `src/tea/cursed_renderer.cr` |
| `8675fd8` (#1896) | Restore Unicode mode on resume | `src/tea/cursed_renderer.cr` |
| `4853fda` (#1897) | Skip redraws when empty or tall views are unchanged | `src/tea/cursed_renderer.cr` (`clearView`, `viewStale`) |

## New upstream tests to port (28)

Re-basing the test manifest added these rows as `missing` in
`plans/inventory/go_test_parity.tsv`; the port must fill them in and flip them to
`ported` (with `crystal_refs`) as the behaviour lands:

- `quit_lifecycle_test.go` (new): `TestProgramQuitUnstarted`,
  `TestProgramSendBeforeRunStillWaits`, `TestKillDuringStartupRace`,
  `TestTeaRunTwice`, `TestProgramPrintAfterExit`, `TestProgramClosesTraceFile`,
  and the rest of the lifecycle set.
- `renderer_park_test.go` (new): `TestRendererQuitWhileParked`,
  `TestRendererStopsTickingWhenIdle`, `TestRendererWakes`, plus the park/idle
  matrix.
- `cursed_renderer_test.go` (+297): `TestCursedRendererSkipsUnchangedView`,
  `TestCursedRendererSkipsUnchangedEmptyAndTallViews`,
  `TestCursedRendererDrawsChangedEmptyAndTallViews`,
  `TestCursedRendererResumeRestoresUnicodeMode`,
  `TestCursedRendererEnablesUnicodeModeForGraphemeWidth`,
  `TestCursedRendererWcWidthDoesNotEnableUnicodeMode`,
  `TestCursedRenderer_insertAboveBeforeFirstFlush`,
  `TestCursedRenderer_insertAboveLineBoundaries`,
  `TestCursedRenderer_insertAboveUsesActiveWidthMethod`,
  `TestCursedRenderer_resizeStaleFrame`.
- `tea_test.go` (+161), `exec_test.go` (+119), `screen_test.go` (+25),
  `logging_test.go` (+32), `tty_linux_test.go` (+91, Linux-only).

## Porting checklist (done)

1. **Sweep before porting.** For each row above, search `src/` for the behaviour
   first — several fixes may already exist under another name (this port has had
   its own renderer-deadline and `insert_above` work). Never add a second
   implementation beside one that already behaves correctly.
2. **Port in release order**, renderer first (done) (`e4d617e` park/idle, then
   `94d45c8`/`6b30ecf`/`4853fda` redraw decisions, then `8675fd8` Unicode mode),
   then lifecycle (`b9e7454`, `55ba0f6`, `5982a61`, `f12b7b4`/`13fb42d`/
   `56a2fe7`), then exec/logging/platform.
3. **Port the upstream tests with the behaviour** and flip their ledger rows.
4. **Regenerate every golden** once the renderer changes land (done):
   `cd bubbletea-examples/goldens && python3 generate.py <all names>`; then review
   the diffs before flipping anything. Expect changes in `space`, `textarea`,
   `paginator` and `list_fancy` first — the park/idle and redraw decisions are
   exactly the paths those captures exercise, and `space`/`textarea` are the two
   pending specs waiting on a renderer that stops redrawing unchanged cells.
5. **Re-derive `spec/parity/v2_control_sequences_spec.cr`** if the prologue or
   epilogue bytes move (the renderer's `start`/`close`/`resume` paths are in this
   range). Its header records the recipe; re-run it twice to prove stability.
6. **Update `plans/parity.md`** (done): front matter `pinned_revision`, the
   "Where we are" baseline line, chunk status, and the pending inventory if the
   renderer fixes un-pend `space`/`textarea`.
7. **Gates** (both repositories): `make format`, `make lint`, `make test`,
   `make check-parity`, `make parity-specs`, `make build-examples`, and
   `crystal spec` in `bubbletea-examples` with `lib/bubbletea` on this `HEAD`.

## Reproducing the comparison

```bash
# full upstream difference
git -C vendor/bubbletea diff v2.1.0..v2.1.2 --stat
git -C vendor/bubbletea log  --oneline v2.1.0..v2.1.2

# declaration-level delta (regenerates plans/inventory/v2.1.2_delta_symbols.tsv)
python3 "$PARITY_SKILL_DIR/scripts/vendor_drift.py" \
  --vendor vendor/bubbletea --old v2.1.0 --new v2.1.2 \
  --scan-subdirs . --language go \
  --ledger plans/inventory/go_port_inventory.tsv \
  --out plans/inventory/v2.1.2_delta_symbols.tsv

# re-base the generated manifests against the new pin
PORT_PARSER=regex ./scripts/ensure_parity_plan.sh . vendor/bubbletea go regex 1
```

## Divergences and notes

- **No exported API moved**, so the source ledger and `go_port_inventory.tsv` keep
  their rows; only the `# baseline=` headers changed.
- `vendor_drift.py` is a *report*, not a re-base input: it is keyed on tree-sitter
  kinds while the ledgers are keyed on discovery kinds. Join by name; re-base from
  the generated manifest (done) plus curated rows (preserved).
- The `renderer_park_test.go` behaviour (stop the ticker while idle) interacts
  with this port's `Program#start_renderer`, which was hand-fitted to Go's
  `time.Ticker` schedule. Port it from the Go source, not from the diff alone.

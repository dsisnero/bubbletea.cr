# bubbletea.cr — v2.1.2 → v2.2.0 Update Plan

**Upstream:** `github.com/charmbracelet/bubbletea`
**Pinned (target) baseline:** `f510168` (v2.2.0, bumped 2026-11-28)
**Previous pinned:** `38ddf5f` (v2.1.2) — the baseline the port, the goldens and
every curated ledger row were built against
**Submodule:** `vendor/bubbletea`
**Parent plan:** [plans/parity.md](parity.md)
**Delta report:** [plans/inventory/v2.2.0_delta_symbols.tsv](inventory/v2.2.0_delta_symbols.tsv)

---

## Status

**Ported (2026-11-28).** All eight functional commits are ported, the 24 new
upstream tests are in the suite, and the example the release added
(`examples/program-resume`) has a Crystal port, a parity spec and a golden.
Gates are green. What is left is the release itself and the five captures that
the new `insertAbove` ordering made timing-dependent (see **Goldens** below).

### Ported

- [x] `7ab4335` (#1852) — colors compared by value (`color_equal`) and a
  renderer exception in the ticker fiber recovering into a program shutdown.
  `TestCursedRenderer_viewColorChanges` → `spec/cursed_renderer_spec.cr`,
  `TestTeaRendererFlushPanic` → `spec/tea_spec.cr`.
  `TestCursedRenderer_uncomparableViewColors` is `skipped`: Crystal has one
  color type (`Colorful::Color`, three floats), so uncomparable color values
  cannot exist; the redraw decision it exercises is covered by the
  view-color-changes spec.
- [x] `7dd9c4c` (#1853) — the SIGINT/SIGTERM traps now stay installed until the
  end of `run` (after the terminal is restored) instead of being reset when
  shutdown starts; a second signal during shutdown is caught and dropped.
  `TestHandleSignalsCatchesSecondSignalDuringShutdown` → `spec/tea_spec.cr`
  (send a real SIGINT, wait for `running?` to drop, send a second one; the
  process surviving is the assertion, as upstream)
- [x] `bc55190` (#1876) — `shutdown_input` owns the cancel reader: forget it
  before closing (so a later run cannot close it twice), wait a bounded 500 ms
  for the read loop, and defer the close to a fiber while the loop still uses
  it. `read_loop` now takes its per-run state (`done`, `scanner`, `errs`) as
  arguments so a loop that outlives shutdown cannot race a later run.
  `TestProgramCanceledInput` → `spec/tty_spec.cr`. The four `shutdown_input_test.go`
  white-box tests (`TestShutdownWaitsForCancelableInput`,
  `TestShutdownDefersCloseAfterInputTimeout`, `TestShutdownClosesInputOnce`,
  `TestShutdownInputFallbacks`) are `skipped`: they drive Go's unexported
  `cancelReader`/`readLoopDone` fields with `testing/synctest`, and the port
  keeps those fields private, so the invariants live in `shutdown_input` and are
  exercised end to end by the canceled-input spec.
- [x] `9c65983` (#1879) — `Program#flush` returns the write error instead of
  raising, `keep_write_err`/`first_write_err` remember the first one, and `run`
  reports it once the terminal is restored. Kept at every output write path:
  the queued-output flush, the renderer frame flush, `insertAbove` prints,
  `stop_renderer`'s final flush/close, `restore_terminal_state`, and
  `release_terminal`. The per-run error is cleared when a run starts again.
  `TestTeaRunReturnsWriteError`, `TestTeaRunWriteErrorDoesNotCarryOver` and
  `TestTeaRunReturnsPrintWriteError` → `spec/tea_spec.cr`.
- [x] `b681f23` (#1741) — `insertAbove` flushes the queued view first (unless the
  view enters the alt screen), so printed lines go above what is on screen
  instead of racing the ticker's frame. `flush` is split into a locking wrapper
  and `flush_locked`, and the renderer exposes `scr` for the specs (the same
  seam Go's in-package tests use with `r.scr.SetPosition`).
  `TestCursedRenderer_insertAboveFlushesQueuedView`,
  `TestCursedRenderer_insertAboveAfterLeavingAltScreen` and
  `TestCursedRenderer_insertAboveBeforeEnteringAltScreen` →
  `spec/cursed_renderer_spec.cr`; the existing before-first-flush and
  line-boundary specs were updated the way upstream updated them.
  Four example goldens moved with it (see **Goldens** below).
- [x] `585149e` (#1894) — `drain_query_replies` sends a DA1 request and reads
  input until the terminal answers it, so replies to earlier queries do not end
  up in the shell (#1590). `note_query` records when a query was written (from
  `execute_query` and from the renderer's new `on_query` hook); `shutdown` and
  `release_terminal` drain, and the latter delivers what it read back to the
  program. Constants `QUERY_DRAIN_TIMEOUT` (500 ms) and `QUERY_REPLY_WINDOW`
  (1 s).
  Divergence: the drain relies on its timeout instead of the program context,
  because `ExecutionContext` carries one cancel listener. (ultraviolet
  `v1.1.11` also could not deliver the DA1 answer, so an earlier revision matched
  it in the raw bytes; `v1.1.12` fixed that and the workaround is gone — see
  [shards_issues/ultraviolet.2.fixed.md](../shards_issues/ultraviolet.2.fixed.md).)
  All six `tty_drain_test.go` tests → `spec/tty_spec.cr` and
  `spec/cursed_renderer_spec.cr`.
- [x] `b78ae0e` (#1905) — `ansi` bump: the local pin is `e1d4aff`, which
  carries OSC 7577 (`Ansi::ProgramResume`, `Ansi.set_program_resume`,
  `Ansi.clear_program_resume`); `shard.lock` is gitignored, so this is a
  dependency state rather than a tracked diff
- [x] `bb45cb6` (#1908) — Program Resume Protocol (OSC 7577):
  `View#program_resume`, `Tea::ProgramResume` (alias of the `ansi` type), the
  renderer's resume token, report/clear on change, re-report on resume, the
  argument copy in `render`, and the token stripped from `ExecProcess` children.
  `TestCursedRenderer_programResume`,
  `TestCursedRenderer_programResumeWithoutToken` and
  `TestExecProcessProgramResumeToken` → `spec/program_resume_spec.cr`.
  The example is ported in `bubbletea-examples` (`eaaadd2`): a byte-exact
  golden for the unsupported side plus a signed-report check for the supported
  side, because a report embeds the pid and the time.

What this bump did:

- `vendor/bubbletea` → `v2.2.0` (`f510168`, tag object `3bd0485`).
- `# baseline=` headers in all three `plans/inventory/go_*.tsv` → `v2.2.0`.
- New upstream symbols recorded as backlog: 1 port/source row
  (`programresume.go::type::ProgramResume`) and 3 example rows
  (`examples/program-resume`) as `missing`/`skipped`, and 24 test rows as
  `missing`. No row was added for anything already tracked — the pin added no
  other source item and removed none (`577` API items, `92` tests, unchanged
  shape).
- `make format`, `make lint`, `make test` and `make check-parity` are green on
  the bump alone (`PARITY_DISCOVERY_BACKEND=regex`).

**Resolved dependency.** The Program Resume Protocol (OSC 7577) types live in
`x/ansi`, which upstream bumped `v0.11.9 → v0.12.0` in this release. The Crystal
`ansi` shard now carries the same protocol (`Ansi::ProgramResume`,
`Ansi.set_program_resume`, `Ansi.clear_program_resume`,
`Ansi::ProgramResumeTokenEnv`) and this repository's local pin is `e1d4aff`
(gitignored lockfile), so `bb45cb6` is unblocked.

## Release scope

10 commits between the tags, 8 of them functional: 19 files,
**1497 insertions / 59 deletions**. Two commits are tag-only (`4d61172`
`v2.1.3`, `f510168` `v2.2.0`) and carry no code. Only two exported declarations
were added — `type ProgramResume = ansi.ProgramResume` and
`View.ProgramResume` — so this is otherwise a behaviour release: renderer
write-error reporting, `insertAbove` ordering, shutdown input ownership, signal
lifetime, terminal-query draining, and the resume protocol.

| Upstream commit | Change | Crystal target |
| --------------- | ------ | -------------- |
| `7ab4335` (#1852) | Don't panic on uncomparable `color.Color` values (`colorEqual` compares RGBA) | `src/tea/cursed_renderer.cr` (`view_equals`, cursor/foreground/background comparison) |
| `7dd9c4c` (#1853) | Keep the signal subscription alive until `Run` returns; keep handling a second SIGINT/SIGTERM during shutdown | `src/tea.cr` (`start_signal_handler`, `stop_signal_handler`, `handle_signals`) |
| `bc55190` (#1876) | Synchronise cancelled input cleanup: `shutdownInput` owns the reader, closes it once, 500 ms bound | `src/tea.cr`, `src/tea/tty.cr` (`read_loop`, `wait_for_read_loop`) |
| `9c65983` (#1879) | Return the first output write error from `Program.Run` (`keepWriteErr`/`firstWriteErr`) | `src/tea.cr` (`run`, `flush`, `insert_above` path, `stop_renderer`), `src/tea/tty.cr` (`restore_terminal_state`) |
| `b681f23` (#1741) | Flush the queued view before `insertAbove` (and wrap flush errors) | `src/tea/cursed_renderer.cr` (`insert_above`, new `flush_locked`) |
| `585149e` (#1894) | Drain terminal query replies before releasing the terminal (`noteQuery`, `onQuery`, DA1 marker, 500 ms drain / 1 s reply window) | `src/tea.cr` (`execute_query`, `release_terminal`, `shutdown`), `src/tea/cursed_renderer.cr` (`query`) |
| `b78ae0e` (#1905) | Bump `x/ansi` `0.11.9 → 0.12.0` (carries OSC 7577) | `shard.yml`/`shard.lock` `ansi` pin — needs the Crystal `ansi` port first |
| `bb45cb6` (#1908) | Program Resume Protocol (OSC 7577): `View.ProgramResume`, renderer resume token, set/clear on change, re-report on resume, strip the token from `ExecProcess` children, new example | `src/tea.cr`, `src/tea/cursed_renderer.cr`, `src/tea/renderer.cr`, `src/tea/nil_renderer.cr`, `src/tea/exec.cr`, `bubbletea-examples` |
| `4d61172`, `f510168` | Release commits | none |

## New upstream tests to port (24)

Already in `plans/inventory/go_test_parity.tsv` as `missing`; flip each row to
`ported` with its `crystal_refs` as the behaviour lands.

- `cursed_renderer_test.go` (+203): `TestCursedRenderer_uncomparableViewColors`,
  `TestCursedRenderer_viewColorChanges`,
  `TestCursedRenderer_insertAboveFlushesQueuedView`,
  `TestCursedRenderer_insertAboveAfterLeavingAltScreen`,
  `TestCursedRenderer_insertAboveBeforeEnteringAltScreen`.
- `programresume_test.go` (new, +182): `TestCursedRenderer_programResume`,
  `TestCursedRenderer_programResumeWithoutToken`,
  `TestExecProcessProgramResumeToken`.
- `shutdown_input_test.go` (new, +227): `TestShutdownWaitsForCancelableInput`,
  `TestShutdownDefersCloseAfterInputTimeout`, `TestShutdownClosesInputOnce`,
  `TestShutdownInputFallbacks`, `TestProgramCanceledInput`.
- `signals_test.go` (+66): `TestHandleSignalsCatchesSecondSignalDuringShutdown`.
- `tea_test.go` (+114): `TestTeaRunReturnsWriteError`,
  `TestTeaRunWriteErrorDoesNotCarryOver`,
  `TestTeaRunReturnsPrintWriteError`, `TestTeaRendererFlushPanic`.
- `tty_drain_test.go` (new, +197): `TestDrainQueryReplies`,
  `TestReleaseTerminalDeliversQueryReplies`, `TestShutdownDrainsQueryReplies`,
  `TestDrainQueryRepliesNoPendingQuery`, `TestDrainQueryRepliesOldQuery`,
  `TestCursedRendererReportsQueries`.

## Porting checklist (done)

1. **Sweep before porting.** Search `src/` for each behaviour first — several
   fixes overlapped with work this port already did its own way
   (`insert_above`'s before-first-flush height, the renderer stop handshake,
   `cancel_reader` ownership, the signal traps). Never add a second
   implementation beside one that already behaves correctly; record a
   divergence if the Crystal structure makes Go's shape impossible.
2. ~~**Unblock OSC 7577 in `ansi` first.**~~ **Done** — the shard carries the
   resume protocol and the local pin is `e1d4aff`. `programresume.go` is now
   blocked only on the `tea` side (`bb45cb6`).
3. **Port the behaviour commits in release order**, each with its upstream
   tests: `7ab4335` (color comparison) → `7dd9c4c` (signal lifetime) →
   `bc55190` (input ownership) → `9c65983` (write errors from `Run`) →
   `b681f23` (`insertAbove` flush) → `585149e` (query drain) → `bb45cb6`
   (resume protocol).
4. **Port the example.** `examples/program-resume/main.go` needs a Crystal port
   in `bubbletea-examples`, a parity spec, and a golden — the first example that
   depends on an environment token (`OSC7577_TOKEN`), so the capture has to pin
   whether the token is set (the harness can run it both ways: "supported" and
   "not supported by this terminal").
5. **Regenerate the goldens** once the renderer commits land
   (`cd bubbletea-examples/goldens && python3 generate.py <names>`, run twice):
   `b681f23` changes when a queued view is drawn relative to printed lines, and
   `7ab4335` changes color-equality decisions. Expect movement in the print-heavy
   captures (`simple`, `paginator`, `tui_daemon_combo`) before anything else.
   OSC 7577 output only appears when the token is in the environment, so the
   existing captures should not move for the resume commit.
6. **Re-derive `spec/parity/v2_control_sequences_spec.cr`** and
   `spec/startup_shutdown_sequences_spec.cr` if the prologue/epilogue bytes or
   the query stream move — `585149e` adds a DA1 request to the shutdown path and
   `bb45cb6` writes to `start()`/`close()`.
7. **Flip the ledger rows** (1 port/source row, 24 test rows) as each commit
   lands, then update `plans/parity.md`: front matter `pinned_revision`, the
   "Where we are" block, the chunk-status row, and the pending inventory.
8. **Gates** (both repositories): `make format`, `make lint`, `make test`,
   `make check-parity`, `make parity-specs`, `make build-examples`, and
   `crystal spec` in `bubbletea-examples` with `lib/bubbletea` on this `HEAD`.
9. **Release** (`shard.yml` version, `Bubbletea::VERSION`, changelog, tag) only
   once steps 1–8 are done, as with `v2.1.2`.

### Goldens after `b681f23`

`bubbletea-examples` re-generated four captures from the new pin
(`colorprofile`, `package_manager`, `query_term`, `window_size`) and its
`goldens/go.mod` now requires `bubbletea/v2` v2.2.0 and `x/ansi` v0.12.0; the
rest of the set is byte-identical against the v2.2.0 tree.

`chat`, `dynamic_textarea`, `progress_animated`, `set_terminal_color` and
`textinputs` now capture *either* order depending on whether the ticker drew
before the print arrived, so their v2.1.2 captures were kept as the stable ones.
That is upstream nondeterminism, not a port difference: it is the capture
determinism work in step 4 below (drop the racing timer messages, or compare
the frame set) before those can be regenerated.

## What moves with the pin

- The ledgers are baseline-scoped: already re-based here (`# baseline=` headers
  plus the backlog rows), **not** appended across versions.
- Goldens are still v2.1.2 artifacts. They stay valid while the port implements
  v2.1.2; they are re-generated in step 5, not before.
- `goldens/go.mod` replaces both pinned Go modules, so a re-run materialises the
  new `examples/` sources (including `program-resume`) from the v2.2.0 tree.
- `docs/go_*.tsv` (coarse ledgers) only assert that upstream paths and their
  Crystal counterparts exist; the pin added paths but removed none, so they are
  unchanged and their checks still pass.

## Reproducing the comparison

```bash
# full upstream difference
git -C vendor/bubbletea diff v2.1.2..v2.2.0 --stat
git -C vendor/bubbletea log  --oneline v2.1.2..v2.2.0

# declaration-level delta (regenerates plans/inventory/v2.2.0_delta_symbols.tsv)
python3 "$PARITY_SKILL_DIR/scripts/vendor_drift.py" \
  --vendor vendor/bubbletea --old v2.1.2 --new v2.2.0 \
  --scan-subdirs . --language go \
  --ledger plans/inventory/go_port_inventory.tsv \
  --out plans/inventory/v2.2.0_delta_symbols.tsv

# the pin-specific additions, without touching curated rows
PORT_PARSER=regex ./scripts/generate_source_parity_manifest.sh . temp/src.tsv vendor/bubbletea go "" 1
PORT_PARSER=regex ./scripts/generate_test_parity_manifest.sh . temp/test.tsv vendor/bubbletea go 1
comm -13 <(grep -v '^#' plans/inventory/go_test_parity.tsv | cut -f1 | sort) \
         <(grep -v '^#' temp/test.tsv | cut -f1 | sort)
```

## Divergences and notes

- **No exported API moved** except the two additions above, so every existing
  `go_source_parity.tsv` / `go_port_inventory.tsv` row keeps its Crystal target;
  only the `ProgramResume` row is new.
- **`vendor_drift.py` is a report, not a re-base input.** It is keyed on
  tree-sitter kinds while the ledgers use discovery (regex) kinds; the 284
  `added` rows it lists include unexported declarations, methods on existing
  types and every line of the new example. Join by name, and re-base from the
  generated manifest.
- **`View.ProgramResume` is a pointer with a slice field.** Go clones `Args` in
  `render()` so a model reusing its slice cannot rewrite what was last reported;
  the Crystal port must copy the array for the same reason.
- **Go compares colors by RGBA, not by `==`.** Crystal value types compare by
  fields, so the panic case does not exist, but comparing the *rendered* value
  (as the terminal sees it) is still the semantics to preserve — verify rather
  than assume `==` is equivalent.
- **Signal lifetime maps onto Crystal's global traps.** Go's fix keeps
  `signal.Notify` alive until `Run` returns; the port resets its traps in
  `stop_signal_handler`, so the equivalent is to keep them installed through
  `shutdown` and only reset at the end of `run`.
- **The query drain needs an output parser.** Upstream re-reads the tty with a
  fresh `uv.TerminalReader` and stops on the DA1 reply. The port's input path is
  `ultraviolet`'s reader too, so this is portable — but only if the port's
  `tty_input`/`input` ownership matches Go's (see `bc55190`, step 3).

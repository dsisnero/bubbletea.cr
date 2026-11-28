# Example captures and pending specs

Linked from [plans/parity.md](parity.md). Everything here is reference material:
read it when a golden, a parity spec or a pending example is the task.

## Exact pending inventory (4)

`focus_blur` · `space` · `textarea` — each differs from its Go golden only in
renderer *strategy* or in how many frames land in the capture window, with the
reason recorded inline in the spec. `textarea`'s Go capture is not reproducible
(it differs on every Go run), so no fixture can pin it; `space`'s Go capture is
reproducible but this port's frame count is not, so it stays pending on the
strategy difference. Also pending: `spec/canvas_spec.cr`, which is opt-in behind
`-Dteatest` and needs the undeclared `teatest` dev shard plus its own fixture.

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

## Golden rules and recipes

- A golden must be reproducible by its own harness, and all of them regenerate
  through `python3 bubbletea-examples/goldens/generate.py <name>`; running the
  whole set twice is the staleness check.
- **Capture determinism recipes** — reuse these before inventing another: wrap
  the model so `Init` returns nil; send **one key or mouse event per phase, then
  150 ms** (nine frames at 60 fps), typing one character per phase; drop
  timer-driven messages on both sides (`tea.WithFilter` + `capture.Options.Extra`
  for the cursor blink in `split_editors`, status-message timers in
  `list_fancy`, the next job command in `tui_daemon_combo`); pin wall-clock text
  in the spec (`doom_fire`'s elapsed footer); keep random draws off Go's global
  `math/rand` by seeding in the harness (`GODEBUG=randseednop=0`, forced by
  `generate.py`). `chat`, `dynamic_textarea`, `textinputs`, `clickable` and
  `set_terminal_color` were the scripts that still burst events after v2.2.0's
  `insertAbove` flush (`bubbletea-examples` `1a8b594`).
- Three captures take mapping, because a spec may read a golden that is not
  `<name>.go.golden` or a harness may take an argument: `tabs` writes
  `tabs_arrows.go.golden`, `table_arrows_esc` runs `go run ./table arrows`, and
  `pipe_no_input.go.golden` is an explicit exception (the example's own no-stdin
  message, not a TUI capture).
- Known nondeterminism: `textarea` differs on every Go run; `query_term`'s
  startup messages arrive from separate goroutines (its spec compares them as a
  set); `file_picker`'s first frame can flip to "Bummer. No Files Found." under
  load, though it reproduced the committed bytes on five consecutive runs.
- The `textinputs` trailing-space drift was a *cell* bug in `bubbles`, fixed in
  `1dc6521`; earlier notes blaming the `ultraviolet` renderer were wrong.

# Last known state — v2.2.0

Linked from [plans/parity.md](parity.md). This is the release record; the live
hand-off is the "Where we are" block in the parent plan.

### Last known state (2026-11-28)

- Release: `shard.yml` version `2.2.0`, `Bubbletea::VERSION` `2.2.0`, a
  `[2.2.0]` changelog entry dated 2026-11-28, and the annotated tag `v2.2.0`
  (2026-11-28), created after the verification pass below. The tag is local —
  pushing it is a separate, explicit step. Earlier tags: `v2.0.1`, `v2.0.6`,
  `v2.0.8`, `v2.1.2`.
- The verification pass run before tagging (2026-11-28): `make format`,
  `make lint` (19 files, 0 findings), `make test` (214 examples),
  `make check-parity` (577 port items, 577 API items, 92 tests),
  `make parity-specs` (4), `make verify-parity-skill`,
  `make build-examples` from an empty `temp/examples` (66/66 sources),
  `bubbletea-examples` `crystal spec` on this `HEAD` (89 examples, 4 pending), a
  `goldens/generate.py` re-run of `simple`, `paginator`, `program_resume`,
  `chat` and `table_arrows_esc` (all byte-identical), and `git submodule status`
  reporting `vendor/bubbletea` `v2.2.0`, `vendor/bubbles` `v2.2.2`, examples
  `1a8b594`.
- Dependencies: `ultraviolet` `1.1.12` (`Terminal` is a facade over
  `TerminalScreen`, which Bubble Tea does not use — its renderer is built the
  way `vendor/bubbletea` `cursed_renderer.go` `reset()` builds it, so patch
  releases need no renderer change; `1.1.12` also fixed DA1/DA2 delivery, see
  [ultraviolet.2](ultraviolet.2.fixed.md)), `ansi` `e1d4aff` (carries the
  Program Resume Protocol, OSC 7577; 1.1.9 moved the grapheme splitter into
  `ansi`, so both of Go's segmentation modes go through
  `Ansi::Grapheme.cluster_end`), `bubbles` pinned to `v2.2.2` with
  `vendor/bubbles` at `v2.2.2`.
- Ledgers (on `v2.2.0`): port 373 `ported` / 1 `partial` / 243 `skipped`
  (example programs live in the submodule); source 337 `mapped` / 240 `skipped`;
  tests 81 `ported` / 3 `partial` / 8 `skipped`, no `missing` rows.
- Pins: `vendor/bubbletea` `v2.2.0` (`f510168`, previous `v2.1.2` `38ddf5f`),
  `vendor/bubbles` `v2.2.2`, `ultraviolet` `1.1.12`, `ansi` `e1d4aff`. The port,
  the goldens and the shard are v2.2.0.
- Fixtures: `spec/parity/v2_control_sequences_spec.cr` is re-derived from Go and
  verified against the pinned sources, `spec/startup_shutdown_sequences_spec.cr`
  pins Go's exact startup/shutdown bytes for a fast-quit program, and the example
  goldens are produced by `bubbletea-examples/goldens` (`generate.py`).
- Golden rules worth keeping: a golden must be reproducible by its own harness
  (`prevent_quit`'s was not — it matched bubbles v2.0.0 because the resolver
  served the registry copy; `goldens/go.mod` now replaces both pinned Go
  modules), and every capture sends one key or mouse event per phase, 150 ms
  apart, because the v2.2.0 `insertAbove` flush made burst-paced scripts race
  the ticker. All TUI goldens regenerate through that one entry point, verified
  by running the whole set twice; three exceptions are documented below it:
  `textarea` (Go itself differs on every run), `query_term` (startup messages
  from separate goroutines; the spec compares them as a set) and `file_picker`
  (its first frame can flip under load).

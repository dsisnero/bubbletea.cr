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
- **Previous baseline**: `v2.1.2` (`38ddf5f`) — what the port was before the
  [v2.2.0 update plan](bubbletea-v2.2.0-update.md) landed

## Where we are

**Pin: `v2.2.0` (`f510168`), bumped, ported, released and tagged 2026-11-28.** All eight
functional commits of the release are ported, the 24 new upstream tests are in
the suite, and `examples/program-resume` has a Crystal port, a spec and a golden.
The submodule, the ledgers, the port and the shard are all `v2.2.0`, tagged
`v2.2.0` on 2026-11-28, and the example goldens were re-generated from the new
pin: the captures that the new `insertAbove` ordering made race the ticker were
re-paced so regenerating the set twice changes nothing.

- Dependencies: `ultraviolet` **1.1.12**, `ansi` **`e1d4aff`** (carries the
  Program Resume Protocol, OSC 7577), `bubbles` **v2.2.2** (tag) with
  `vendor/bubbles` **v2.2.2**. `goldens/go.mod` replaces both pinned Go modules,
  so goldens build from the same widget and runtime sources the port tracks.
- Ledgers (all three on `v2.2.0`): port **373 `ported` / 1 `partial` / 243
  `skipped`** (example programs live in the submodule); source **337 `mapped` /
  240 `skipped`** (577 items); tests **81 `ported` / 3 `partial` / 8 `skipped`**,
  no `missing` rows.
- Suites: **214 library examples**, **89 example specs (0 failures, 4 pending)**.
- Every example file has a parity spec and a Go golden, `glamour` excepted (it
  needs a shard).

**Current focus:** `v2.2.0` is ported, released and tagged. What is left is
optional coverage and the three documented capture exceptions.

**Next up (in order):**

1. **Optional coverage** — `canvas`'s teatest spec (needs the dev shard plus a
   fixture at `spec/golden/canvas.golden`), `glamour` (needs a shard), and the
   three pending example specs (`space`, `textarea`, `focus_blur`), which need a
   screen-level comparator before they can be re-opened. Details:
   [captures](captures.md).
2. **`shards_issues/lipgloss.1.md`** — indexed colours render as RGB; the fix is
   in lipgloss `2.1.1` but this repo and `bubbletea-examples` still resolve
   `2.0.1`/`2.0.4`. Rename it once either pin moves and its suite is green.

## Resume in one line

From the repository root run `make format`, `make lint`, `make test`,
`make check-parity`, `make parity-specs`, `make build-examples`, and in
`bubbletea-examples` (with `lib/bubbletea` synced to this repository's `HEAD`)
`crystal spec` — expect **214 library examples**, **89 example specs, 0 failures,
4 pending** and every parity gate green. `v2.2.0` is tagged, so everything from
here is optional coverage: start at **Next up** item 1.

## Chunk status

| Area | Status | Notes |
| ---- | ------ | ----- |
| Core runtime | Complete | `tea.go`, `commands.go`, `options.go`, `exec.go` |
| Terminal I/O | Complete | TTY delegated to `ultraviolet` (documented) |
| Input, messages, logging | Complete | Keys, mouse, clipboard, focus, paste |
| Upstream v2.0.8 → v2.1.0 upgrades | Complete | See the per-release plans in [plans/](.) |
| Upstream v2.1.2 upgrade | Complete, released | [Plan](bubbletea-v2.1.2-update.md) |
| Upstream v2.2.0 upgrade | Complete, released `v2.2.0` | [Plan](bubbletea-v2.2.0-update.md) — 8 commits, 24 tests, one new example, goldens re-generated |
| Program Status Protocol (OSC 7501) | Complete | Types/encoder from `ansi`, replies typed by `ultraviolet` |
| Program Resume Protocol (OSC 7577) | Complete | `View#program_resume`, `ExecProcess` token stripping, `examples/program-resume` |
| Example parity | 66 of 66 files, all with a Go golden | `glamour` excepted (blocked on its shard) |
| Lint baseline | Complete | `make lint` — 0 findings |
| Test-ledger audit | Complete | 81 `ported` / 3 `partial` / 8 `skipped`, no `missing` rows |

## Gates

```bash
make format && make lint && make test
make check-parity          # per-symbol ledgers (forwards to the parity skill)
make parity-specs          # example parity specs in this repo
make build-examples        # every example compiles against src/
make verify-parity-skill   # confirm the skill + parser backend
```

`PORT_PARSER=regex` and `PARITY_DISCOVERY_BACKEND=regex` are the authoritative
mode; the coarse `docs/go_*.tsv` ledgers are checked separately
(`make check-go-*`). The full command list, including the adversarial signoff,
is in [roadmap](roadmap.md#verification).

## Where the details live

- **v2.2.0**: [update plan](bubbletea-v2.2.0-update.md) ·
  [declaration delta](inventory/v2.2.0_delta_symbols.tsv) ·
  [last known state](last-known-state.md)
- **Captures, pending specs, determinism recipes**: [captures.md](captures.md)
- **Feature roadmap, divergences, ledger shapes**: [roadmap.md](roadmap.md)
- **Earlier releases**: [v2.1.2](bubbletea-v2.1.2-update.md),
  [v2.1.0](bubbletea-v2.1.0-update.md),
  [v2.0.10](bubbletea-v2.0.10-update.md),
  [v2.0.9](bubbletea-v2.0.9-update.md),
  [v2.0.8](bubbletea-v2.0.8-update.md)
- **Shard bugs outside this repository** (with repros and root causes):
  [bubbles.1 (fixed)](../shards_issues/bubbles.1.fixed.md),
  [lipgloss.1 (fix released, pin pending)](../shards_issues/lipgloss.1.md),
  [ultraviolet.2 (fixed)](../shards_issues/ultraviolet.2.fixed.md)

# ultraviolet.2 — a DA1/DA2 answer crashes `TerminalReader#stream_events`

| | |
| --- | --- |
| **Shard** | `dsisnero/ultraviolet` (Crystal port of `charmbracelet/ultraviolet`) |
| **Tested at** | `v1.1.11` (`shard.lock`, root and submodule) |
| **Upstream pin** | `vendor/bubbletea` **v2.2.0** (`f510168`) builds against `charmbracelet/ultraviolet` `6b8d4baf91b4` |
| **Severity** | High — a terminal that answers a Device Attributes request makes the input loop raise instead of delivering the event |
| **Status** | **Fixed on `main` (`4ef23e0`), untagged** — the latest tag is `v1.1.11`, which predates the fix; the port keeps its workaround until a release carries it |
| **Blocker for** | `bubbletea.cr` v2.2.0 `drainQueryReplies` (`585149e`); the port ships a raw-byte workaround, see *Downstream impact* |

## Summary

The decoder returns **`Array(Int32)`** for a Primary Device Attributes (DA1) or
Secondary Device Attributes (DA2) reply. That type *is* a valid single event —
`EventSingle` includes `Array(Int32)` — but `EventScanner` treats **every**
`Array` as a batch of events and casts it to `Array(EventSingle)`, which raises
`TypeCastError`.

`TerminalReader#stream_events` therefore never delivers
`PrimaryDeviceAttributesEvent`; it dies on it:

```
TypeCastError: Cast from Array(Int32) to Array(Array(Int32) | String | ... ) failed,
  at src/ultraviolet/event_scanner.cr:115
```

## Reproduction

Minimal, Crystal only — no Go and no terminal needed (a pipe stands in for the
terminal):

```crystal
require "ultraviolet"

reader, writer = IO.pipe
writer.write("\e[?62;22c".to_slice) # DA1 reply: VT100 with advanced video
writer.flush

cancel = Ultraviolet::CancelReader.new(reader)
driver = Ultraviolet::TerminalReader.new(cancel, "")
eventc = Channel(Ultraviolet::Event).new
done = Channel(Nil).new(1)

spawn do
  begin
    driver.stream_events(eventc, nil)
  rescue ex
    STDERR.puts "#{ex.class}: #{ex.message}" # TypeCastError, see above
  ensure
    done.send(nil) rescue nil
  end
end

done.receive?
```

Expected: `eventc` receives an `Ultraviolet::PrimaryDeviceAttributesEvent`
(`Array(Int32)`, here `[62, 22]`). Actual: the stream raises before sending
anything and closes.

A DA2 reply has the same shape and fails the same way:

```crystal
writer.write("\e[>1;10;0c".to_slice) # DA2 reply
```

`\e[?2026;2$y` (a mode report) is unaffected: `ModeReportEvent` is a struct, so
the batch branch is not taken. This makes the bug easy to miss — every other
reply the port exercises parses fine.

## Go reference behaviour

In `charmbracelet/ultraviolet`, `PrimaryDeviceAttributesEvent` is one event in
the `uv.Event` interface, and `StreamEvents` hands it to the caller. `tea`'s
`drainQueryReplies` (`tty.go`, v2.2.0) depends on exactly that:

```go
case ev := <-eventc:
	if _, ok := ev.(uv.PrimaryDeviceAttributesEvent); ok {
		// Every earlier reply has been read.
		cancel()
		continue
	}
	events = append(events, ev)
```

So the reply is a *single* event upstream; only `.Decode` returning several
events produces a batch.

## Root cause

- `src/ultraviolet/event.cr:1-40` — `EventSingle` ends with `String | Array(Int32)`,
  so a DA reply is a legal single event.
- `src/ultraviolet/event.cr:422-424` — the aliases
  `PrimaryDeviceAttributesEvent` and `SecondaryDeviceAttributesEvent` are both
  `Array(Int32)`; `TertiaryDeviceAttributesEvent` is `String`.
- `src/ultraviolet/event_scanner.cr:112-118` — the batch test is too broad:

  ```crystal
  if event.is_a?(Array)
    event.as(Array(EventSingle)).each { |item| events << item }
  else
    events << event
  end
  ```

  `Array(Int32)` matches `is_a?(Array)`, so the cast fails. The types are
  ambiguous: a batch of events (`Array(EventSingle)`) and a DA reply
  (`Array(Int32)`) are both `Array`.

## Fix landed (untagged)

`main` at `4ef23e0` — *fix(scanner): deliver DA1/DA2 replies as single events* —
takes exactly the approach below: `event.cr` keeps
`alias MultiEvent = Array(EventSingle)` (already present in `v1.1.11`), and
`event_scanner.cr:114` now tests `event.is_a?(MultiEvent)` instead of
`event.is_a?(Array)`, so a DA reply is delivered as one event.

Consuming it needs a tag. As of 2026-11-28 the newest tag is `v1.1.11`, and a
git-ref pin cannot fill the gap: `commit:`/`branch:` in `shard.yml` fails to
resolve against `lipgloss`'s `ultraviolet (*)` requirement (the same packaging
blocker recorded in [ultraviolet.1](ultraviolet.1.md)):

```
- `ultraviolet (commit 4ef23e0)` required by `shard.yml`
- `ultraviolet (1.1.11)` required by `shard.lock`
- `ultraviolet (*)` required by `lipgloss 2.1.1`
```

A `shard.override.yml` does resolve locally (the lock then reads
`1.1.11+git.commit.4ef23e0`), so the fix is verifiable before it is released,
but that file is a local escape hatch, not a packaging answer.

## Suggested fix

Narrow the batch test to the batch type and let the DA reply through as a single
event:

```crystal
if event.is_a?(Array(EventSingle))
  event.each { |item| events << item }
else
  events << event
end
```

`Array(Int32)` is not `Array(EventSingle)`, so DA1/DA2 replies fall into the
`else` branch and are delivered unchanged. Add scanner specs that feed
`\e[?62;22c` and `\e[>1;10;0c` and assert the two typed events, plus one batch
case so the batch path stays covered. `TertiaryDeviceAttributesEvent` is a
`String`, which already collides with the existing `String` member of
`EventSingle` and is not affected by this branch.

## Downstream impact

`bubbletea.cr` — the v2.2.0 query drain (`585149e`): the program sends a DA1
request and reads until the terminal answers it, so replies to earlier queries
do not end up in the shell (issue #1590). It cannot use `StreamEvents` for that
today, because the DA1 answer kills the stream. The port works around it in
`src/tea/tty.cr` (`read_until_da1`): it matches `CSI ? params c` in the raw bytes
and then parses everything before that answer through a reader over a buffer.
Delete that workaround once the scanner fix ships.

Before the drain existed, the crash was latent: nothing in the port sent
`RequestPrimaryDeviceAttributes`, so a DA reply could only arrive from a terminal
answering a probe it never made. Any *other* consumer of `uv` that probes device
attributes hits it immediately.

## Verification after the fix

1. The reproduction above delivers `PrimaryDeviceAttributesEvent([62, 22])`
   instead of raising.
0. Once a release carries `4ef23e0`: `make update`, delete
   `read_until_da1`/`da1_reply_start` from `src/tea/tty.cr` and stream the
   replies like Go (`TerminalReader#stream_events`, stop on
   `PrimaryDeviceAttributesEvent`), drop the `shards_issues` entry from
   `plans/parity.md`, and rename this file to `ultraviolet.2.fixed.md`.
2. `bubbletea.cr`'s `spec/tty_spec.cr` drain specs still pass, with
   `read_until_da1`/`da1_reply_start` removed in favour of the event stream.
3. No regression in the mode-report path (`\e[?2026;2$y`) or in batched events
   (e.g. two keys arriving in one read).

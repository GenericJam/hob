# A native event queue per window

- Date: 2026-12-30
- Status: superseded by `2026-12-30-a-native-event-queue-per-window-works.md`. It was a proposal, and
  the prototype it asks for confirmed it
- Source: GenericJam/gpui#150, "Decided" 16; GenericJam/gpui#147, sections 3 and 4

## Context

The native code keeps one queue of events for all windows, and Elixir drains it. Each new
tree is stamped with the number of events drained so far, across all windows. Controlled
inputs use that number to tell whether a tree already includes what the user typed.

That holds today because one process handles every drained event before it renders. With a
process per window (`2026-12-30-one-process-per-window.md`), a window can render while its
own later events still wait in its mailbox. The stamp would claim they were handled, and an
older value could overwrite newer typing. #147 calls this the part most likely to go wrong
quietly.

## Decision

Keep **one event queue per window in the native code, drained by that window's process.**

This replaces the answer in #147, section 4: route events through Elixir to each window's
process, and have every window send the sequence number of the last event it handled along
with its tree. With a queue per window, neither the routing nor the sequence numbers have to
pass through Elixir.

The roadmap lists this under "Decided" and also says to prototype it first. The status here
stays "proposed" until a prototype has shown that it works.

## Consequences

- Nothing here has been run. If the prototype fails, #147's sequence numbers are the known
  alternative. Record the outcome in a new file either way.
- What the prototype has to show, from #147's "Done when": fast typing in a controlled input
  never loses characters while its window is slow or another window is busy.
- #147, section 3 still applies: the native side sends one "events are waiting" message when
  a queue goes from empty to non-empty, instead of being polled every 16 ms. An event that
  arrives during a drain must cause another notice, so the empty check and the drain need
  the same lock.
- Events for a window that has closed or restarted are dropped and recorded, not silently
  lost.

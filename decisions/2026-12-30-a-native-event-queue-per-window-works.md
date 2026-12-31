# The native event queue per window works

- Date: 2026-12-30
- Status: accepted. Supersedes `2026-12-30-a-native-event-queue-per-window.md`, which proposed it
- Source: hob#12

## Context

The proposal said: one queue in the native code for each window, drained by that window's process,
and a prototype before anything is built on it. The other candidate was a sequence number that
every window sends along with its tree. The prototype had to show that fast typing in a controlled
field loses nothing while its window is slow or another window is busy.

## Decision

The queue per window stays, and Elixir sends no sequence numbers. `Hob.Native.GPUI` is the first
native side of `Hob.Native`.

- **A window has a native runtime to itself,** with its own queue and count. Everything that draws
  a window and sends its events is the code `Hob.Runtime` uses. What differs hangs on one field of
  that runtime: whether there is a process to tell.
- **Queueing and seeing that the queue was empty is one step under its lock,** and so are draining
  and counting. The process is told once, and hob polls nothing. GPUI on X11 still wakes
  its thread for each window it shows, at the display's rate.
- **A queue has no limit.** Leaving out a click or an edit would lose it without a word, and a full
  queue that blocks would stop the user from typing. Only moves are merged. The price is memory:
  each edit holds the field's whole text, so 300 waiting edits of a text of 216 KB took about
  100 MB, and draining them held a scheduler for 31 ms. An ordinary field is far below that.
- **What comes for a window that has closed is counted** (`Hob.Native.GPUI.dropped_events/0`).
- **A window has at most one new tree waiting to be drawn.** A process that updates in a tight loop
  replaces it.
- **A tag travels as a string that holds the term** (`Hob.Event.Tag`). The tree encoding knows
  events by a string already, so nothing in the native code had to change for it. Turned down: a
  table of tags in the native code. An event may come from a tree that has been replaced, so each
  table would have to live until nobody can click in its tree any more.
- **`<text_input>` counts edits too.** It compared values, and lost letters when the same text came
  twice. That was wrong on the old path as well. In a `Hob.Window` the same value again refuses an
  edit in it, as in `UI.input`. Under `Hob.Runtime` it keeps what was typed, as it always has, or
  apps that keep the text elsewhere would lose it.
- **A row of a list knows which tree it came from.** Rows are drawn after the tree, and by then the
  window may have a newer one, since the process no longer waits for the thread that draws.

## What was measured

Linux, X11 without a window manager (Xvfb), software rendering, 20 cores. Keys came through XTest,
as a keyboard's do. At the end the text in the field and in the app was compared with what was typed.
For the times, a key was given to the native window directly, 300 times, without the X server.

| Load | New | `Hob.Runtime` |
| --- | --- | --- |
| 3,000 characters at 94 a second | nothing lost, doubled or moved | the same |
| 200 ms for each edit, 53 a second | the same | the same |
| the same, beside a window in a tight loop | the same; the other window handles 710 to 820 messages a second | the same; the other window handles 3 or 4 a second |
| a wrong letter taken back after every seventh, 20 ms for each edit | the same | `UI.input` the same; `<text_input>` lost 20 of 400 and doubled 14 |
| from the key to the handler, median and 95 % | 0.4 and 0.8 ms | 9 and 17 ms |
| from the key to the frame with the app's answer | 24 and 32 ms | 73 and 107 ms |
| two idle windows, of one core, the processor below 1 GHz | 1.5 to 1.8 % | 11.4 to 11.9 % |

The model of a field, its queue and a slow app runs 2,000 random orders of typing, erasing,
draining, handling, rendering and drawing in every test run. It fails when the empty check leaves
the lock, when the count does, when a process renders before it has handled all it drained, and
with the comparison of values that `<text_input>` had.

## Consequences

- The danger #147 warned of is real: with one queue for several processes the model fails at once.
  `Hob.Window.Server` must go on handling everything it drained before it renders.
- A slow window falls behind by as long as it takes over each edit. At 200 ms each, 1,000 letters
  take 200 seconds. The field shows them at once. Merging the edits of one field would catch up
  sooner, but the app would no longer hear of each.
- Not tried: macOS, Windows, Wayland, a window manager, an input method.
- `Hob.Native.GPUI` lists what its windows don't have yet, menus first of all. What asks for one of
  those is refused by name when it is rendered (`Hob.Element.RefusedError`), or warned of once, as
  menus are: a control that looks alive and does nothing is worse than one that is missing.
- The focus is told to one process, so the screen has one `Hob.Windows`. A second one isn't started.

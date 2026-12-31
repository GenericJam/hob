# A window outlives its process

- Date: 2026-12-30
- Status: accepted. Changes `2026-12-30-one-process-per-window.md`, by which a window whose process
  dies was closed and opened again
- Source: hob#12; measured with the first real windows

## Context

`Hob.Windows` restarts a window's process when it dies. The first form closed the window and opened a
new one. On a bare X server that took 51 to 69 ms. Four or five characters typed at 90 a second went
nowhere, and the window came back at its first size and place. With a window manager the next window
would probably get the focus, and those keys with it.

A crash is the app's fault. It must not cost the person the window.

## Decision

**The window stays, and the next process takes it over.** Its size, place, focus and last picture
stay, and so does what is native in it, as the caret in a text field.

- `Hob.Windows` calls the new `c:Hob.Native.keep/1` for a window whose process has died, and only it
  should. The next `c:Hob.Native.open/4` with that ID gets the window. `keep/1` is refused while the
  process lives, and `open/4` while the window isn't kept.
- **What the user does between the two is dropped and counted,** until the new process's first frame
  is on the screen. It was meant for a picture that process doesn't know: its tag may stand for
  something else by now.
- **That frame decides what a field shows.** Edits that weren't handled are lost.
- **The close button works without a process.** `Hob.Windows` is told, and closes the window without
  asking, because there is no state to ask about. A new process that is stuck in `mount/3` is
  killed for it.
- **The window closes only when it is given up on,** after five restarts in ten seconds or if
  `mount/3` fails.
- One that dies while it is asked to close still stays closed
  (`2026-12-30-a-window-that-dies-being-closed-stays-closed.md`).
- A new `Hob.Windows` closes what an earlier one left behind without a process. Nobody else could.
  A process that is still ending then has its window yet. So each one leaves somebody to look once
  it has ended, who closes the window if `Hob.Windows` is gone by then.

Turned down:

- **Keeping the text the user typed on,** when the new process shows a value the field had before. It
  would mostly be right. But a window can come back on another record, with the same tag and an
  equal value, and then somebody's text ends up in the wrong place. The app knows, hob doesn't.
- **Letting `open/4` take over any window whose process is dead,** without `keep/1`. The close button
  would have nobody to tell in between.

## Consequences

- Measured as before, 20 times: the next process had the window after 3 ms (once 9), and none or one
  character was missing.
- A slow window still loses the edits that waited. An app that can't afford that saves as it goes.
- While `mount/3` runs, the user sees the old picture and nothing answers. A `mount/3` that loads
  something large should use `start_async/3`.
- A window that nobody can see isn't drawn on some systems. Then what is typed into it after a crash
  is dropped until it is uncovered.
- A window whose process hangs, without dying, is as stuck as before.

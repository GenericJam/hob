# A window is told how it is, and comes back where it was

- Date: 2026-12-31
- Status: accepted; built for `Hob.Window`, tried on Linux (X11)
- Source: hob#62, row 4; hob#17

## Context

CaraFile follows the system's dark mode. People expect a window to open where they left it.
`Hob.WindowPlacement` could work out where, but nothing told it where a window is, which displays
there are, or opened a window at a place.

## Decision

- **Three messages, with one shape:** `{:window, :appearance, :light}`, `{:window, :state, map}` and
  `{:window, :place, placement}`. Each process of a window gets all three once its first frame is on
  the screen, also the one after a crash, and then with each change. Of several that wait only the
  newest is kept. No window has to have a clause for them.
- **`remember: :main` is all an app has to write.** The window's process saves the place a second
  after a change and when the window ends, and restores it on the displays there are then. `place:`
  is for an app that keeps places itself.
- **A place is the corner of the window's frame and the size of its contents,** in points of
  the screen. The corner of the contents would make a window sink by its title bar each time it opens.
- **The UI scale has no part in a place,** not in the size either. A window saved at one scale and opened
  at another is as large as the user left it. `size` and `min_size` of the options are a template's
  lengths and are scaled; if the minimum has become larger than the place it wins, and the display wins
  over both.
- **While a window is maximized, minimized or fullscreen its place is the one it returns to.** On X11
  the window manager moves a window before GPUI knows why, so hob asks the X server. A window that
  opens maximized is told the place it was given, not the one it had for a moment.
- **The displays are a call,** `c:Hob.Native.displays/0`. They are needed before there is a window.

Turned down: the place in `{:window, :state, map}`. It changes with every step of a move, the rest
hardly ever.

## What was tried

With openbox, on a virtual display: a window that was moved and closed came back to the same pixel
four times in a row, with a title bar of 20 points. One closed maximized came back maximized, and
returned to its old place from there. Those were runs by hand. The tests run without a window manager
and don't have title bars.

## Consequences

- On Linux the desktop answers in the background whether it is dark. The first window waits for that,
  at most 200 ms, so that a dark desktop doesn't see it flash white. With a slower desktop it hears
  `:light` first, and `:dark` later.
- On Wayland the system places windows. Only the size and whether it was maximized are of use.
- On X11 GPUI knows one display, the whole screen, whatever is plugged in. A window on a second
  monitor comes back there while the screen as a whole has room for it, and is not moved if that
  monitor is off.
- Not tried on macOS and Windows: the corner of the frame there, displays with different scales, and a
  window that was maximized.

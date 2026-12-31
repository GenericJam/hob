# One process per window

- Date: 2026-12-30
- Status: accepted; built (`Hob.Window`, `Hob.Windows`), and on the screen through
  `Hob.Native.GPUI`. A window whose process dies isn't closed any more:
  `2026-12-30-a-window-outlives-its-process.md`
- Source: GenericJam/gpui#150, "Decided" 9 and 10; GenericJam/gpui#147 and its comment

## Context

In the fork, one process (`GPUI.Session`) holds every window and runs every callback. From
reading the code, not from measurements (#147):

- a slow handler holds up every window;
- any change renders every window;
- `self()` in a view is the shared session, so a worker needs the runtime, a window ID and
  `send_view/3` to report back.

Two failures that could stop the whole UI were confirmed and tracked separately (#148).
mob made this change for its screens, then gave each iPad window its own router.

#147 is a proposal. The roadmap decides the unit, the kept state and capped restarts, and
takes the rest of #147 as the plan for step 4. The coordinator's details below come from it.

## Decision

- **`Hob.Window` is the unit an author writes, with one process per window.** It owns its
  assigns, and `self()` in it is that window's process.
- **A coordinator** opens, closes and restarts windows. It is linked to them and traps
  exits, as in mob. It is not involved in ordinary events.
- **A callback that raises keeps the window's previous state,** and the error is logged. The
  same goes for `render/1`. **This differs from mob,** where a crashed screen mounts again
  and loses unsaved assigns. On a desktop that could clear a half-finished form.
- **A window process that dies is restarted** with its original key, ID and arguments. Its
  assigns are lost, and the log says so.
- **Restarts are capped per window.** Without a cap, mob measured about 6,500 restarts a
  second from a screen that crashed on every render.
- **`mount` is optional,** so a window can subscribe in its own process and be restarted
  properly.
- **No virtual DOM.** A changed window sends its whole tree. Add diffing only if a
  measurement shows a need.

Turned down: the name `Hob.Screen`, because on a desktop a screen is a monitor.

## Consequences

- A pane could later have its own process without changing what `self()` means in its window.
- Apps are ported once, in roadmap step 4. It is done when a handler that sleeps 10 s in one
  window doesn't delay another, and CaraScan and CaraFile run on it.
- Snapshots of all windows, and opening a window along with an assigns change, are one step
  in one process today. Both have to keep working across several.
- Events need new routing: `2026-12-30-a-native-event-queue-per-window.md`.
- Still open in #147: what dev reload does when one window can't render the new code, and
  what can still hold up the one UI thread all windows share.

# Close asks the window, and Quit asks every window

- Date: 2026-12-30
- Status: accepted; written into the contract (`Hob.Native`). Nothing sends them from a menu yet
- Source: hob#12

## Context

`2026-12-30-where-standard-menu-items-live.md` gives every app Close and Quit in its menus. The
contract left open what a window hears of them.

## Decision

As every desktop app does it:

- **Close in the menu, or its shortcut, is the same as the close button.** The window that has the
  focus gets `{:window, :close_request}` and decides in `handle_close/1`.
- **Quit asks every window, one after the other, the same way.** A window that stays open, for a
  note that isn't saved, stops the quit.
- **The system shutting down asks the same way,** in the time the system gives. An app that can't
  answer isn't waited for for ever.

Turned down: sending them as clicks. Every app would have to write the same clause, and one that
forgot it would have a Close that does nothing.

## Consequences

- An app that wants to ask before it closes writes one callback, whatever the user did.
- Quit has to wait for each window's answer, so it belongs in `Hob.Windows`. That is to be built
  together with the native menus.

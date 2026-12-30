# GPUI draws, the OS does services

- Date: 2026-12-30
- Status: accepted, to be reconsidered at the end of roadmap step 3 (below)
- Source: GenericJam/gpui#150, "Decided" 13 and 14, "Keeping the way out open", step 3

## Context

mob reaches the phone through SwiftUI and Compose, the systems' own toolkits. hob needs its
own way onto the desktop, on macOS, Windows and Linux.

## Decision

**GPUI is always there.** It opens the window, does the layout and draws hob's own
components. No OS buttons or fields are mixed in.

**The OS does services:** file dialogs, notifications, the tray, the clipboard, password
storage, opening links and the Mac menu bar.

Turned down: native toolkits. That would be three to maintain, and Linux has no single one.

**The point to reconsider is step 3**, the move to the official Rust crates. CaraScan and
CaraFile must then pass a check by hand on all three systems:

- accented and Japanese typing;
- a real screen reader;
- two monitors with different scaling;
- sleep and wake;
- Wayland (elixir-crab/gpui#20).

If typing or accessibility can't be fixed, stop before step 4, the mob-shaped core.

## Consequences

- hob's controls are its own, so typing and accessibility depend on GPUI and on us. That is
  why the check is by hand and comes before apps are ported to the new core.
- A few rules keep the way out open at little cost. They are not features to build now:
  - Apps and plugins call `Hob.*` modules, never the native binding directly.
  - A window's name, state and messages live in Elixir. Only one module talks to the
    native side.
  - A window's background is optional, so something behind GPUI's drawing can show through
    later.
  - Plugins can get the window's native handle and run code on the UI thread. Neither is
    public today.
- These rules don't cover the drawing vocabulary, which is GPUI's on purpose. See
  `2026-12-30-gpuis-words-for-drawing-the-desktops-for-the-app.md`.

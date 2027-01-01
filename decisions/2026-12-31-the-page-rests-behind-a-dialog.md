# The page rests behind a dialog

- Date: 2026-12-31
- Status: accepted; built for a `Hob.Window` (review of hob#101)
- Adds to: `2026-12-31-each-window-has-its-own-menus.md`

## Context

`UI.Overlay.dialog` is modal, but the window's shortcuts went on behind it. With "Really delete?" open,
Delete still deleted, unless the app took it out of `shortcuts/1` itself. `Hob.Runtime` always did it so.

## Decision

- **While a dialog is open, the window's shortcuts rest**, whatever their priority, and so do the menu
  items that only send a click, with their keys. The items are grey.
- **What the system or hob does itself goes on:** the items of Edit, Close, Quit, Hide, Minimize.
- **`in_dialog: true`** on a shortcut or an item keeps it.
- **It is done where the frame is made** (`Hob.Window.Resting`), from `open` in the tree. So it holds
  before the dialog is drawn, and a test without a screen sees the same.
- **A `Hob.View` stays as it is.** Its apps may count on it.

Turned down: doing it in the native side, which knows a dialog only once it is drawn.

## Consequences

- After Escape the dialog is gone at once, and the shortcuts are back when the window has handled the
  `{:change, tag, false}`.
- About and Settings rest too: they are clicks.

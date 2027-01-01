# Each window has its own menus

- Date: 2026-12-31
- Status: accepted; built. Tried on Linux, and on GitHub's Mac and by hand on Windows 11 since 31 December 2026
- Source: hob#65, row 9 of #62. Carries out `2026-12-30-menus-are-described.md`

## Decision

- **The menus go to the native side with each frame** and belong to the window, as its shortcuts do. The
  bar is made anew only if they changed. While the user is in it, it stays as it is until they
  leave it.
- **Windows and Linux: a bar inside each window,** gpui-component's, patched so that each bar can have
  menus of its own. Alt with a letter opens a menu, a letter alone chooses in it. The letters are
  underlined once the bar has the keyboard, as Windows does.
- **macOS: the system's one bar shows the menus of the window that has the focus.** When no window has
  it, the last ones stay, so that Quit works without a window.
- **The native side does what `os_action` says.** An editing item goes to the text field that has the
  focus. If none has, the window hears a click. It hears one too when Copy took text selected
  outside a field: it may have something of its own selected.
- **Close is a close request, Quit is told to `Hob.Windows`.** Both work by key as well, also in a
  field.
- **An item's icon isn't drawn yet,** and the log says so once. hob has no names for icons so far.

Turned down: one bar for the whole app on Windows and Linux too, which gpui-component has. Two windows
of an app can have different menus, and one that is disabled in one can be enabled in the other.

## Consequences

- An app with windows of `Hob.Runtime` and of `Hob.Windows` at once has one bar on a Mac for both kinds.
  It isn't put back when a window of the old kind gets the focus.
- On a Mac GPUI never forgets a shortcut it was given. One of an item that is gone does nothing.

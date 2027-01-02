# gpui_platform_windows (patched copy)

The published crate `gpui_platform_windows` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **`path_dialog`** (`src/platform.rs`): the dialogs for files, as the patch to `gpui` describes them.
  Upstream's owner is the window that is active just then; here it is the one that asks. Tried by
  hand on Windows 11.
- **`open_external`** (`src/platform.rs`): as the patch to `gpui` describes it, by upstream's `open_target` and
  `open_target_in_explorer`, whose errors upstream only logs. Upstream's `open_target_in_explorer` refuses
  a path with slashes, as Elixir has them, and a drive (`item_in_explorer`).
- **A window is created on its display** (`src/window.rs`, `opening_bounds`): at the place and in the
  size it opens with. Upstream creates it at `CW_USEDEFAULT`, mostly on the primary display, and moves
  it. If the two displays have different scales, Windows sends `WM_DPICHANGED` on the way with a size
  multiplied by their ratio, and GPUI takes it: from 150 % to 100 % a window lost a third.
- **A window comes to the front without an Alt** (`src/window.rs`, `activate`, `come_to_front`): Windows
  allows it only after some input, so upstream presses Alt. That gives the keyboard to the menu bar,
  hob's or that of the program in front. Here it is a mouse that doesn't move. If the program in front
  has locked its place (`LockSetForegroundWindow`), which only Alt ends, it is Alt with an unused key.
- **The UUID of a display is its monitor's** (`src/display.rs`, `display_name`): made from the device
  path of the monitor. Upstream makes it from `\\.\DISPLAY1`, a number that Windows gives out anew, so
  two displays could change places, and a remembered window opened on the other one.
- **The title bar's mode** (`src/util.rs`, `src/platform.rs`): it is painted at once when the system turns
  light or dark. Windows 10 and Server 2022 kept the old one until the window was activated. And
  `App::set_window_appearance` fixes it against the system, which upstream does on macOS only. With a
  high contrast theme the title bar has that theme's colours.

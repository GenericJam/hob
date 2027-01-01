# gpui_platform_windows (copy)

The published crate `gpui_platform_windows` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **A window is created on its display** (`src/window.rs`, `opening_bounds`): at the place and in the
  size it opens with. Upstream creates it at `CW_USEDEFAULT`, mostly on the primary display, and moves
  it. If the two displays have different scales, Windows sends `WM_DPICHANGED` on the way with a size
  multiplied by their ratio, and GPUI takes it: from 150 % to 100 % a window lost a third.
- **The UUID of a display is its monitor's** (`src/display.rs`, `display_name`): made from the device
  path of the monitor. Upstream makes it from `\\.\DISPLAY1`, a number that Windows gives out anew, so
  two displays could change places, and a remembered window opened on the other one.

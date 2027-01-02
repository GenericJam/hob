# gpui_platform_linux (patched copy)

The published crate `gpui_platform_linux` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **`simulate_scale_factor`** (`src/gpui_platform_linux.rs`, `src/linux.rs`, `src/linux/x11.rs`,
  both `client.rs`, both `window.rs`), for the inspector's `display_scale` (`hob_nif`'s
  `window_state.rs`): the running client's windows take another scale factor, or the
  display's again, as if the display's had changed.
  X11: the client keeps the scale it read from the server (`platform_scale_factor`) and reads
  input at the simulated one; each window keeps its place and its content's size in points,
  asks the server for that size in device pixels at the new scale and calls its resize
  callback with it at once (`X11WindowStatePtr::set_scale_factor`), its `WM_NORMAL_HINTS`
  minimum rescaled before that (`rescale_minimum_size`, which rounds up, so the minimum can
  be a pixel larger afterwards); its renderer follows the `ConfigureNotify`.
  Wayland: the client is remembered in a thread-local (`CLIENT`, as X11's) and a window keeps
  the compositor's scale (`platform_scale`); `rescale` and `simulate_scale` give it the
  simulated scale where it draws through a viewport at a fractional scale (the compositor
  fits any buffer to the viewport), else the compositor's.
- **`render_to_image`** (both `window.rs`, `Cargo.toml`), for the inspector's screenshots:
  `PlatformWindow::render_to_image` (feature `test-support`, as on macOS and Windows) calls
  the window's `WgpuRenderer::render_to_image`, a patch in `gpui_renderer_wgpu` beside this
  crate. `test-support` therefore also enables the renderer's and an optional `image`.
- **Minimum size in device pixels** (`src/linux/x11/window.rs`): a window opens with its
  `WM_NORMAL_HINTS` minimum in device pixels, rounded up; upstream writes points, too small
  on a scaled display.
- **Focus without a window manager** (`src/linux/x11/window.rs`), as on a bare Xvfb:
  `PlatformWindow::activate` raises the window and gives it the input focus itself;
  upstream's `_NET_ACTIVE_WINDOW` request goes unanswered. With one running it sends that
  request, as upstream. `map_window` likewise gives a newly shown window the input focus, as
  a window manager does (`focus_opened_window`); one opened with `WindowOptions::focus` false
  (`focus_on_open`) leaves the focus where it is. A window manager is running
  (`window_manager_running`) when the root's `_NET_SUPPORTING_WM_CHECK` names a window whose
  own names itself, or else when some client has selected the root's SubstructureRedirect.
- **Held keys on X11** (`src/linux/x11/client.rs`, `KEYMAP_STATE` in `window.rs`): auto-repeat
  is reported as `KeyDownEvent::is_held`, as on macOS, Windows and Wayland; upstream always
  says `false` on X11. The client turns on XKB's detectable auto-repeat, so the server sends
  a held key's repeats as presses without the release before each, and `HeldKeys` tracks the
  keys down: a press of a key already down is a repeat. A release, the window losing the
  focus or closing forgets it; the KeymapNotify after each FocusIn says which keys are down
  then, so a key held across a focus change stays held. With an input method (XIM)
  connected, the keys down change as an event is forwarded to it, and a press sent back
  keeps the `is_held` it had then; an event sent back never changes the keys down, and
  accounts for those forwarded before it that the input method consumed. A server without
  detectable auto-repeat keeps reporting repeats as new presses (logged once at start).
- **`KeyEventCoalescer`** (`src/linux/x11/client.rs`): upstream's coalescing of the events read
  in one go, moved out of `process_x11_events` so it can be tested. With detectable
  auto-repeat on, no release waits to be dropped by a press within 20 ms: every release is
  real, and a quick second press is a press. Without it, a release waiting is let through
  before the next replaces it; upstream loses the first of two releases in a row.
- **`draw_if_obscured_x11`** (`src/linux/x11/client.rs`, re-exported to the root): draws a frame of
  a mapped window the server reports fully obscured, whose refresh loop is stopped: the frame
  an Expose would draw. `hob_nif`'s `covered.rs` calls it so the inspector reads a covered
  window. Only a window the Composite extension doesn't redirect is ever reported obscured
  (`Xvfb -extension Composite`).
- **`appearance_pending`** (`src/linux/xdg_desktop_portal.rs`, `src/linux.rs`,
  `src/gpui_platform_linux.rs`): whether the desktop portal has yet to say if the desktop is dark.
  `hob_nif`'s `window.rs` holds the first window for the answer, a moment at most: upstream opens
  it light and turns it dark.
- **Changes of the desktop's settings** (`src/linux/xdg_desktop_portal.rs`): hob listens before it asks for
  the first values. Upstream asks for five first, and misses a change that comes meanwhile.
- **Files dragged over X11** (`src/linux/x11/xdnd.rs`, which is wholly ours; `client.rs`; `INCR` in
  `window.rs`): upstream reads the first 4 KB of the list of files a drag brings, asks for the list again at
  each move until it is there, takes nothing from a source that sends it in pieces (INCR), forgets a drop
  that comes before the list, and believes any message of any program. `xdnd::Drag` is a state machine for
  one drag over one window: idle, requested, receiving, done. It says what counts as an answer and stops
  at 16 MiB and 100,000 files; the `xdnd_` functions of the client do what it says, with a window for each request and a
  timer of 10 seconds while one runs. A refused or failed drop is told to the source (`XdndFinished`),
  and a source that dies ends its drag. Tested in the file,
  by `file_drop_test.exs` and by `windows/transfers_test.exs`, whose driver plays well-behaved and
  hostile sources through the X server.
- **Lists of files** (`src/linux/file_list.rs`, which is wholly ours; `x11/clipboard.rs`, `wayland/clipboard.rs`,
  `wayland/client.rs`, `read_fd_within` in `platform.rs`): upstream never asks the clipboard for files, and
  reads a list dropped over Wayland without a limit. Now what was copied in a file manager is read as files,
  with the text beside them as on macOS, and every list has the limits of a drag over X11: 16 MiB, 100,000
  files, 10 seconds. `uri_list_paths` keeps bytes that aren't UTF-8. X11 is tested by
  `windows/transfers_test.exs`, whose driver owns the clipboard. Of Wayland only the reading from the pipe and
  the list are tested, in `platform.rs` and the file: nothing here runs a Wayland compositor.
- **Window geometry follows the client inset** (`src/linux/wayland/window.rs`,
  `set_client_inset`): a toplevel's geometry is set again when the inset changes. Upstream
  sets it only at the next configure; until then the shadow counts as part of the window, and
  the next configure's size then grows the window by the inset. It matters only when the inset
  changes after the first configure: 0.3.0 draws a new window before that, so an inset set by
  its first frame is already counted. This one had no marker in the old copy.
- **No KDE blur protocol** (`Cargo.toml`, both files in `src/linux/wayland`): the dependency
  `wayland-protocols-plasma` and what used it are gone. The crate says MIT, but the code it
  builds is generated from protocol files of which many, `blur.xml` among them, are
  LGPL-2.1-or-later, and hob wants no LGPL file in the build. Nothing in hob asks for a blurred
  window. One that does (`WindowBackgroundAppearance::Blurred`) is still blurred where the
  compositor has `ext-background-effect`, which GPUI prefers anyway; elsewhere it is simply
  see-through, with no error. Plasma dropped the old protocol in 6.7, by upstream's comment.

## Changed in the move from Zed's `gpui_linux` (`1662f5f`)

- The `destroyed` checks are gone with the field: 0.3.0 takes a window out of the client's map
  as it is dropped (`X11Window::drop`), so the map never holds a destroyed one. A window
  dropped by another's resize callback during `set_scale_factor` is known by its missing
  renderer.
- `renderer` is an `Option` in 0.3.0; `render_to_image` fails with an error when it is gone.
- `CLIENT` is set where the connection is made (`X11Connection::attach`,
  `WaylandConnection::attach`), so it follows a switch of display server.

No patch was dropped: 0.3.0 has none of them.

## Not patched, for callers

- `current_platform(false)` is headless whenever `GPUI_HEADLESS` is set, to any value. Use
  `linux_platform(WindowingModes::all())` for real windows regardless.
- `compositor_name()` says `headless` until `Application::run` has connected.
- **`path_dialog`** (`src/linux/path_dialog.rs`, which is wholly ours; `platform.rs`,
  `display_connection.rs`, `window_identifier_of` in both clients): the dialogs for files of the portal,
  as the patch to `gpui` describes them. Besides the window that asks, the types and the folder: a
  portal that dies is an answer, so is a dialog that ended by itself, which upstream tells as
  cancelled, and of files without a path on this computer upstream leaves some out without a word.
- **`open_external`** (`src/linux/open_external.rs`, which is wholly ours; `platform.rs`): the portal, with the
  window that asks and with its answer, the file manager on the bus to show a file, and only without
  them `xdg-open`. Upstream runs `xdg-open` first for a link, and nobody hears how it went.

## Tests

The unit tests are in `src/linux/x11/client.rs` (coalescing, held keys, KeymapNotify),
`src/linux/x11/xdnd.rs` (dragged files) and `src/linux/x11/window.rs` (the window manager check and
opening focus, on an Xvfb of the test's own). On Linux `mix rust.test`, a part of `mix ci`, runs them and
upstream's with the workspace's. The crate is no member, so alone it needs hob's own beside it:
`cargo test -p hob_nif -p gpui_platform_linux --all-features --lib`.
The E2E suite covers the rest in real windows; `covered_window_test.exs` needs
`xvfb-run -s "-screen 0 1280x1024x24 -extension Composite"`.

# gpui (patched copy)

[`gpui` 0.3.0](https://crates.io/crates/gpui/0.3.0) from crates.io, substituted through
`[patch.crates-io]` (`../README.md`, which also says how to move to a new version).
Apache-2.0, as published. `README.md` is the crate's own; its docs include it.

It exists for the inspector: animation time a test or an agent can pause, step and finish,
input it can record and simulate, windows it can read as a screen reader does. The rest are
fixes and small additions to drawing, focus and hit testing.

Every changed place is marked `HOB PATCH`; two source files and a test are wholly ours. Our
tests here run with the crate's own (`cargo test -p gpui --features test-support` in a copy
that has a `[workspace]` above it and Zed's `assets/fonts` three directories above `src`, which
the published crate leaves out). `hob_nif` has the tests `mix ci` runs, named below.

## The patches

**Animation clock** (`src/animation_clock.rs`, new; `src/elements/animation.rs`,
`src/elements/img.rs`). A process-global clock (`gpui::animation_clock`) for
`Hob.Inspector.clock`. Running, it is real time minus the time spent paused (one atomic load
until anything changes it); paused, `advance` moves it; finished, `is_finished()` tells
animations to draw their end. `transition_timer` and `timer` race the executor's timer against
the next clock change; `caret()` says what text carets do; `step_frames` steps an animated
image through every frame whose delay passed.

- `AnimationElement` and `SpringAnimationElement` read their time through `now_at` the
  executor's. Finished, an animation draws what reduced motion draws and a spring settles.
  While time stands still neither asks for frames, nor for the timed re-renders of
  `Animation::with_steps` and `with_max_fps`; those are due in the executor's time, which the
  clock may be far from.
- Animated images step on clock time, show their first frame while finished, and ask for no
  frames while time stands still.
- Not on the clock: `Svg::with_timed_transformation`, new in 0.3.0, which moves sprites just
  before each present. Neither hob nor gpui-component 1.2.0 uses it; look again at the next
  version. Nor input timing (momentum, double clicks) and executor timers in general.
- Tested: `tests/animation_clock.rs` (a program of its own, the clock being the process's),
  `hob_nif`'s `src/clock.rs`, `clock_test.exs` (E2E).

**One focus handle on two elements** (`src/tab_stop.rs`, `src/window/a11y.rs`). A wrapper that
gives a control its role and Tab stop, and the control inside tracking the same handle, as
`UI.input` does. It is one Tab stop, at the outer element's place and with its `tab_stop`;
upstream keeps a node for each, so Shift+Tab from the inner one lands on the same handle and
never leaves. And the inner node is the focused one for assistive technology; upstream panics
in debug builds at the second `set_focus`. Two different handles focused in a frame still do.
Tested in both files and `a11y_test.exs` (E2E).

**Pressed styles** (`src/elements/div.rs`). An element with only `active` / `group_active`
styles gets the hitbox its press is tested against, and a hidden element follows its group's
press, so `invisible group-active:visible` shows it (its listeners moved into
`paint_active_listeners`). Tested in `src/hob_patch_tests.rs` and `state_styles_test.exs`.

**Hover under a resting pointer** (`src/elements/div.rs`). An element remembers the hover it is
painted with; upstream remembers only what a move of the pointer changed. One that appears under
a pointer that rests is painted hovered, and upstream's stays so after the pointer left, until
something else draws the window. Tested in `resting_pointer_test.exs` (E2E).

**What is invisible isn't told** (`src/window/a11y.rs`, `src/elements/div.rs`). An element with
`visibility: hidden` or `display: none` and all that is in it have no accessibility nodes, as in a browser. Upstream
writes them before it looks at `visibility`. If a state of its group can show it, as with `invisible
group-hover:visible`, it keeps them. Tested in `hob_nif`'s `invisible_nodes_test.exs` and
`os_a11y_atspi_e2e_test.exs` (E2E).

**`HitboxBehavior::Cover`** (`src/window.rs`, `src/window/native_view.rs`), with
`Window::insert_hitbox_mark`: takes the pointer, not the wheel, from the hitboxes between two
marks only, and lets drags through. `BlockMouse` and `BlockMouseExceptScroll` take it from the
elements around as well. For the scrollbar drawn over content (`hob_nif`'s
`src/element/scroll.rs`). `Hitbox::is_hovered_at` and the hit test of native views, new in
0.3.0, honour it too; they don't know of a drag. Tested in `src/hob_patch_tests.rs`,
`scroll_test.exs` and `hob_nif`'s `drop_target.rs`.

**Held keys** (`src/app.rs`, `src/window.rs`). `KeystrokeEvent::is_held` for keystroke
observers and interceptors, so a shortcut can run once per press, and
`Window::dispatch_key_down(keystroke, is_held, cx)` to simulate a repeat. Tested in
`src/hob_patch_tests.rs` and `command_repeat_test.exs`.

**Observing and simulating input** (`src/window.rs`, `src/platform.rs`).
`observe_platform_input` sees every event a platform window delivers before it is dispatched,
simulated input excepted; `observe_platform_ime` sees every edit an input method makes
(`PlatformImeEdit`). The recorder needs both. `Window::with_input_handler` runs with the
focused element's input handler from inside an update, for `Hob.Inspector.compose`: the
platform-facing methods go through the async context, which an update has leased. Tested in
`hob_nif`'s `src/record.rs`, `record_test.exs` and `compose_test.exs`.

**Simulated appearance** (`src/app.rs`, `src/window.rs`). `App::simulate_window_appearance`
makes the app and its windows report light or dark and runs the appearance observers, as a
change of the system's setting does. `App::set_window_appearance` isn't that: it sets the
window chrome, on macOS only. Tested in `src/hob_patch_tests.rs` and `environment_test.exs`.

**`ListState::visible_range`** (`src/elements/list.rs`). The items in the view as last laid out. 0.3.0 tells
them only in a scroll event, as they were before the scroll, and gives no place for the items of a list
that hangs at its end (`ListAlignment::Bottom`). Used by and tested in `hob_nif`'s
`virtual_collection.rs`.

**`ExternalPaths::too_large`** (`src/interactive.rs`). Stands for files whose list was longer than the
platform takes, so that a drop target can say so. It is one path with a zero in it, which no real one has:
the crates for macOS and Windows build the struct, so it can't have another field. Used by
`gpui_platform_linux` and `hob_nif`'s `drop_target.rs` and `display.rs`. `ClipboardItem::text`
(`src/platform.rs`), which gives the names of copied files if there is no text, leaves it out, and puts each
name on a line of its own: upstream has nothing between them. Tested in `windows/transfers_test.exs`.

**`App::end_external_paths_drag`** (`src/app.rs`). Ends a drag of files from outside whose
window closed under it and so never hears `FileDropEvent::Exited`; the next drag kept its paths
otherwise. Tested in `hob_nif`'s `src/window.rs`.

**Accessibility in test windows** (`src/platform/test/window.rs`, `src/app/test_context.rs`).
0.3.0 can connect a simulated screen reader; this adds the tree it gets (`a11y_tree`), actions
it asks for (`simulate_a11y_action`), and `simulate_a11y_activation`, which says whether the
window has accessibility. For `Hob.Test.aria_snapshot/2`. Tested in `src/hob_patch_tests.rs`.

**No zero byte to a screen reader** (`src/window/a11y.rs`, `src/window.rs`). D-Bus carries none, and
one in any string ended `accesskit_unix`'s event loop and so accessibility for the whole app. Every
string of every node is looked at once a frame, and only one with a zero byte is copied. Tested in
`a11y.rs`, `text_input_test.exs` and `os_a11y_atspi_e2e_test.exs` (E2E).

**Digits of one width** (`src/styled.rs`, `src/style.rs`, `src/text_system/font_features.rs`).
`Styled::tabular_nums` and `normal_nums` turn the font feature `tnum` on or off among the other
features. Tested in `hob_nif`'s `src/numeric_digits_tests.rs`.

**Separators don't start a line** (`src/text_system/line_wrapper.rs`, `break_indices`). 0.3.0
breaks lines by UAX #14, which made most of the old patch needless: glue holds, and there is
one rule for wrapped, truncated and shaped text. But UAX #14 breaks after any space, so `·` `•`
`‧` `∙` `⋅` `–` `—` still start lines (`one` / `· two`), and `—` also without a space; and it
breaks between a dash and a no-break space. Those breaks are taken out of the list. Tested in
the file and in `hob_nif`'s `src/line_wrap_tests.rs`.

**Atlas edge texels** (`src/assets.rs`, `src/window.rs`). Images share atlas textures and are
sampled linearly, so a scaled image's edge took in its neighbour's colour. Each is uploaded with
its edge pixels repeated one texel around it (`RenderImage::atlas_data`) and only the image
itself is painted; an empty frame paints nothing instead of panicking. From SteffenDE's fork
(df6001a4). One of gpui's tests has a budget of exactly one image and now allows for the edge.
Tested in `hob_nif`'s `src/atlas_edge_tests.rs` and `image_atlas_edge_test.exs`.

**Rounded overflow clips** (`src/rounded_clip.rs`, new; `src/window.rs`, `src/elements/div.rs`,
`src/view.rs`, `src/path_builder.rs`, `src/scene.rs`). Content masks are rectangles in every
renderer, so what is painted inside a `rounded-[8px] overflow-hidden` element is clipped to its
corners before it gets there, the same on every system:

- Quads and images take corner radii from the clip (`RoundedClip::round`). A corner on the
  clip's gets its radius; one further in, outside the arc, gets the largest radius that cuts
  nothing inside the arc, so a sliver outside may stay.
- Paths are cut (`RoundedClip::clip_path`). An arc stands for the half-planes under some of its
  tangents, whose corners lie at most a tenth of a device pixel outside it. What lies beyond a
  tangent is moved straight onto it, curve by curve (`PathCurve::cut`): the contours stay
  closed, wind around every point inside as before and around none outside, under both fill
  rules, and need no tessellation. A path no curve of which passes an arc keeps its curves; a
  path away from the corners costs one look at its bounds. Gradients stay where the uncut path
  had them.
- A cached view has the clips around it in its cache key.
- `Window::largest_rounded_clip` is for a picture drawn in tiles (`hob_nif`'s
  `src/picture_tiles.rs`): a corner has to fit in one tile.
- Not clipped to the arc, only to the rectangle: text, SVGs, shadows, and a quad or image
  reaching more than half a pixel past the clip's edge. Overlays are outside every clip.
- `Window::rendered_scene`, `bench-support` upstream, is there with `test-support` too, and
  `Path::covers` is for tests.
- Tested in the file (with a property over random paths, fills and strokes), in `hob_nif`'s
  `src/rounded_clip_tests.rs` and in `rounded_clip_test.exs` (E2E, pixels).
- **`Platform::path_dialog`, `PathDialog`** (`src/platform.rs`, `src/app.rs`): one call for the
  system's dialogs for files, with the window that asks, the types of file and the folder to start in,
  which `prompt_for_paths` and `prompt_for_new_path` don't pass on. A platform without it shows its
  own, without those.
- **`Platform::open_external`, `ExternalTarget`** (`src/platform.rs`, `src/app.rs`): opens a link or a
  file, or shows one, and answers whether the system took it. `open_url`, `open_with_system` and
  `reveal_path` only log that. A platform without it does as those do, and says that it worked.
- **`Window::painted_focus_mark`, `Window::painted_tab_stop_since`** (`src/window.rs`, `src/tab_stop.rs`): whether Tab
  stops at anything painted between two points of a frame. What scrolls is a stop if nothing in it is
  (`hob_nif`'s `src/element/scroll.rs`, tested by `scroll_keys_test.exs`).
- **`Styled::scrollbars`** (`src/style.rs`, `src/styled.rs`, `src/taffy.rs`): space for the scrollbar at the bottom, at the
  right, or both. Upstream reserves `scrollbar_width` for both or none. And `src/elements/div.rs`,
  `clamp_scroll_position`: what a scrollbar takes counts as out of view. The last row was behind one at the
  bottom. Tested by `sideways_scrollbar_test.exs`.

**Bringing an element into view** (`src/reveal.rs`, new; `src/window.rs`, `src/elements/div.rs`).
A `List` follows `Window::request_autoscroll`, and a scrolling `div` didn't follow anything, so Tab went
to elements nobody saw. A key that moves the focus, or `Window::reveal_focus`, now has the next frame
bring the focused element into view in all scrolling elements around it, `uniform_list` included, each
by the shortest way; one that is larger than the view shows its start. Only that frame: a click, a
redraw or the wheel is never answered with scrolling. `Window::last_revealed` says what is then seen of
it, and `Window::reveal_debug_selector` is for tests. Tested in
`hob_native`'s `reveal_test.exs`, natively and E2E.

**How far a `div` scrolls** (`src/taffy.rs`; `src/window.rs`; `src/elements/div.rs`: `clamp_scroll_position`, `room`, and the
size of the content). Upstream leaves out the border, so the end of the content stayed behind it. And it
adds the padding to absolute children too, as hob's are that draw the scrollbar and measure, and begins at
the first child, even a hidden one in the corner: what has padding scrolled with nothing out of view. Now
the content is measured from where it begins after the padding, and absolute children end without it, as in a browser.
`ScrollHandle::inside` says where the content is seen; `ScrollHandle::top_item`, `bottom_item`,
`scroll_to_item`, `scroll_to_top_of_item`, `logical_scroll_top` and `logical_scroll_bottom` go by it too.
Tested in `src/hob_patch_tests.rs` and `hob_native`'s `scroll_border_test.exs`.

**An element's place with its border** (`src/window.rs`, `Window::border_around`; `src/elements/div.rs`). The
inspector measures an element with a child that fills it, and such a child is laid out inside the border.
Tested in `hob_native`'s `place_with_border_test.exs`.

## Dropped in the move from Zed `1662f5f` to 0.3.0

- `src/app/entity_map.rs`, leak reports only on request: `test-support` no longer turns on leak
  detection (`build.rs`; `LeakDetector` is behind `cfg(any(test, gpui_leak_detection))`).
- `src/text_system/line_layout.rs` and six of the seven places in `line_wrapper.rs`: see
  separators above.
- In the test window, keeping the accessibility callbacks: 0.3.0 does.
- Cutting triangles: paths are curves now.
- The rewritten `Cargo.toml` and the copied licence: the published ones stand by themselves. Ours
  adds one `[[test]]`.

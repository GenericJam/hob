# gpui-base (patched copy)

[gpui-base 1.2.0](https://crates.io/crates/gpui-base/1.2.0) as published, with the changes
below, each marked `HOB PATCH:`. Apache-2.0, as upstream. It holds the behaviour behind
`../gpui-component`; until gpui-component 1.0 both were one crate, so patches made there
before are here now. Seeing the changes: `diff -r` against the published crate.

## Changes

- **Animation clock** (`gpui::animation_clock`, `Hob.Inspector.clock`). All motion reads the
  clock, asks for no frames while it stands still, and is at its end when it is finished.
  - `src/motion.rs`, `src/motion/presence.rs`, `src/motion/sequence.rs`: value transitions,
    springs, presence, keyframes and sequences, through `motion_now`, `motion_finishes` and
    `request_motion_frame`. This covers the switch, checkbox, progress, dialog and accordion of
    gpui-component, which each had a patch of their own before. Once finished, motion stays at
    its end when the clock runs again. Repeating keyframes also stop at their end, not their
    start; nothing in gpui-component or hob uses them.
  - `src/scrollbar.rs`: the fade, the thumb's width and the 2 s a scrollbar stays. A finished
    clock shows the idle appearance; hovering, dragging and always-shown scrollbars as usual.
    The limit on redraws while dragging stays on real time.
  - `src/toast.rs`: a finished clock completes a toast's way in and out. Its time to stay
    stands still. (`now` comes from the caller.)
  - `src/input/base/blink_cursor.rs`: the caret is hidden, steady or blinking as
    `animation_clock::caret()` says. `Theme::cursor_blink` can't hide it.
- **A disabled input says so** (`src/input/base/state.rs`): the accessibility node of the
  editor is marked disabled. Upstream marks only the frame around it, which has no role when
  the editor carries it, so assistive technology saw a field it could type in.
- **A drag can be ended from outside** (`src/input/base/state.rs`): `cancel_mouse_gesture` is public.
  A `<text_surface>` ends one when it gets another document. Tested in `windows/text_surface_test.exs`.
- **A scrollbar that hides shows for the wheel over a `ScrollableMask`** (`src/scrollbar.rs`). The mask ends the
  event in the capture phase, and the scrollbar waited for it in the bubble phase. gpui-component's own table
  has the same fault; it paints the mask first, so it would need that changed too.
- **What a popover says it is** (`src/popover.rs`, `Popover::content_node`): upstream has a dialog without a name
  around whatever opens, a menu too. Tested in `hob_native`'s `overlay_nodes_test.exs`.
- **Where the thumb is** (`src/scrollbar.rs`, `Scrollbar::tells_thumb`): for the inspector, which names the scrollbar
  at the bottom of a `data_table` and a `code_viewer`. Tested in `hob_native`'s `table_scrollbars_test.exs`.
- **What shows inside the border** (`src/scrollbar.rs`, `src/virtual_list.rs`): `ScrollbarHandle` for
  `ScrollHandle`, `UniformListScrollHandle` and `VirtualListScrollHandle` uses `inside()` for `viewport_bounds` and `content_size`, so they fit `max_offset`.
- `Cargo.toml`: the test target `hob`.

Not on the clock: hover and tooltip delays, auto-scroll, scroll bounce, and the fade of
streamed Markdown (`src/text/stream_fade.rs`), which hob doesn't draw.

## Dropped with 1.2.0

- The selection an input method gives inside its marked text: `replace_and_mark_text_in_range`
  counts it in the new text's UTF-16 units from where the text starts.
- Copy and cut in a masked input: `is_copyable` refuses both.
- Our own text runs, `SetTextSelection` and `SetValue` for screen readers (`input/a11y.rs`):
  `src/input/base/a11y_text.rs` does this. hob uses it.

## Tests

`tests/hob.rs` has a test for each change; each fails against the published sources. It is a file of its own because the clock is the process's. Cargo runs it
only from a workspace that has this directory as a member (with `../gpui` in its
`[patch.crates-io]` and the `gpui-fast*` dev-dependencies removed, or they are built too):

    cargo test -p gpui-base --features test-support --test hob

The crate's own unit tests (`--lib`) read the gpui-kit repository's `README.md` from the
directory two levels above this one.

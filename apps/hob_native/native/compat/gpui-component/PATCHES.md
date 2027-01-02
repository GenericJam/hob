# gpui-component (patched copy)

[gpui-component 1.2.0](https://crates.io/crates/gpui-component/1.2.0) as published, with the
changes below, each marked `HOB PATCH:`. Apache-2.0, as upstream. It builds against
`../gpui` and `../gpui-base`; motion, the caret, scrollbars and text accessibility are patched
in `../gpui-base`. Seeing the changes: `diff -r` against the published crate.

## Changes

- **Animation clock** (`gpui::animation_clock`, `Hob.Inspector.clock`):
  - `src/notification.rs`: notifications come, stay and go on the clock's time.
  - `src/sidebar/mod.rs`: the timer that ends hiding the sidebar.
  - `src/root.rs`: the timer that gives the focus back after a dialog closes.
- **Dialogs** (`src/dialog/dialog.rs`, `src/root.rs`):
  - `Dialog::close_button_identity`: the close button's accessibility id and a focus handle the
    app keeps.
  - `Dialog::observers`: elements over the panel and over the close button, where `hob_nif`
    records them for the inspector.
  - `Dialog::body_focus`: the content's focus handle, which has the focus while no control in
    the dialog does. A press on the title or the padding focuses it, and so does losing the
    focus, or closing a dialog above it that was opened from a control no longer there.
    Upstream would focus the dialog's own container.
  - `Dialog::exit_transition(false)` closes at once, whatever the entrance. While a dialog
    fades out it takes the clicks where it was; `hob_nif` has none fade.
  - Closing one dialog or all of them without an exit transition (that, reduced motion,
    `DialogEntrance::None`) lets go of a focus inside, as upstream does with one. Left on what
    is no longer drawn, it stopped Tab from moving.
  - The style's own minimum and maximum size count as far as the window holds them. Upstream
    lets a minimum height (its own 6rem too) run off a small window and ignores `max_h`.
- **Buttons** (`src/button/button.rs`): `Button::observer` draws an element over the button that
  isn't its content, so an icon button stays one. The dialog's close button uses it. Outlined
  danger, warning, success and info buttons have the text colour of the filled ones. A button that
  is loading tells assistive technology that it is disabled, since it takes no click.
- **Inputs** (`src/input/input.rs`): `Input::observe_buttons` lets the host record the buttons the field adds. `Input::value_exposed(false)` keeps the text out of the
  accessibility tree. Upstream gives a masked field's once the eye button shows it.
- **Default themes** (`src/theme/default-theme.json`, which can't have a mark): text has a contrast
  of at least 4.5 to 1. Light: `danger`, `warning`, `success` and `info` are darker shades, and
  their buttons have text of their own (`button.*.foreground`); so has `muted.foreground`. Dark:
  text on a filled tag, the text of those buttons, and table headings. Upstream has 1.5 to 4.4.
  The light `ring` is a shade darker, and the ring isn't half clear (`FOCUS_RING_OPACITY` in
  `src/styled.rs`, `src/input/group.rs`, `src/slider.rs`): it has 4 to 1 where upstream has under 2. A test in `hob_nif`'s `theme_colors.rs` measures them.
- **Combobox** (`src/combobox.rs`): `accessibility_label`, `accessibility_id` and `accessibility_value`, which
  `Select` has and gpui-base's combobox takes. Upstream's has the focus and no name.
- **Radio** (`src/radio.rs`): `Radio::focus_handle` tracks a handle its group owns, so the group
  can move the focus with the check.
- **Switch** (`src/switch.rs`): `Switch::track_focus` tracks a handle the app keeps, as
  `Button::track_focus` does, so `hob_nif` needs no focusable element of its own around it (a
  second Tab stop).
- **Checkbox** (`src/checkbox.rs`): `Checkbox::track_focus`, the same.
- **Sidebar** (`src/sidebar/mod.rs`): `Sidebar::list_state` takes the state of the list of groups
  from the caller, to scroll it and read its position; `Sidebar::underlay` draws an element first
  inside the sidebar, where `hob_nif` records it.
  `SidebarMenuItem::role` (`src/sidebar/menu.rs`): hob draws an item inside a button of its own,
  so the row takes `None` and isn't in the accessibility tree a second time.
- **Menus** (`src/menu/popup_menu.rs`, `src/menu/mod.rs`): `menu::observe_menus` installs an
  observer that each popup menu calls as it draws itself and its items (`MenuPart`).
  `PopupMenuItem::shows_key` shows a shortcut that is no binding of the keymap, and
  `PopupMenuItem::letter` underlines the letter that chooses an item. What is typed in a submenu stays
  in it.
- **Menu bar** (`src/menu/app_menu_bar.rs`): `AppMenuBar::of` and `set_own` give a bar menus of its own
  (`BarMenu`); upstream has one set for the whole application. `open_by_letter` opens one by its
  letter, `is_on_titles` says whether the keys go to the titles. A submenu that is opened
  and entered in one step, as by its letter, keeps the focus, though it isn't drawn yet. A menu of
  such a bar that is opened with the keyboard has its first item highlighted.
- **Native menus** (`src/native_menu/mod.rs`): `native_menu::set_drawn_menus(true)` draws
  `NativeMenu` in the window on every platform, as on Linux. The menus of macOS and Windows block
  the app until a person dismisses them, which a headless window or an agent can't.
- **Icon of a large button** (`src/button/button.rs`): 16 points, as high as its text. Upstream has 24.
- **Tabs** (`src/tab/tab.rs`): a tab with a label and an icon shows both. Upstream shows the icon alone.
- **Lists** (`src/list/list.rs`): a disabled item's row says so to assistive technology. Upstream
  marks the element inside it, which has no role and so isn't in the tree.
- **Text colours on popovers**: menu items (`src/menu/menu_item.rs`), options
  (`src/searchable_list/item.rs`) and the search field (`src/list/list.rs`) are drawn in the
  popover's text colour. Upstream draws them in the window's `foreground`.
- **Lengths in rems** (`sizing::scaled`, `sizing::scaled_px` in `src/sizing.rs`): a window's rem grows
  with hob's UI scale, and so does what upstream gives in rems. What it gives in pixels didn't: the
  padding of fields, lists and table cells, a dialog's padding, the default widths of a sidebar, a
  vertical slider's height, the gap between a dropdown and its field, and where the tick of a checkbox is.
  One-pixel borders and the corner radii of the theme stay.
- `Popover::content_node` (`src/popover.rs`): hands on that of gpui-base, and `DropdownMenu` (`src/menu/dropdown_menu.rs`) has no dialog
  around its menu.
- `Cargo.toml`: the test target `hob`.

Not on the clock: hover and tooltip delays, the clipboard button's feedback, type-to-select,
list timers, the carousel, settings pages and speech.

## Dropped with 1.2.0

- `Button::focus_handle`, `Button::accessibility_id`, `Button::accessibility_label`: now
  `Button::track_focus`, and the other two under the same names.
- `Checkbox::accessibility_label`: now upstream's, under the same name.
- `Dialog::centered(bool)`: now `Dialog::centered()`. A shadow in the dialog's style stays.
- `ListDelegate::is_item_enabled`: now `is_item_disabled`. The arrow keys pass over disabled items,
  and Enter doesn't choose one (`SearchableListAdapter::confirm`).
- `Theme::option_highlight_foreground`: the highlighted option is drawn in `accent_foreground`.
- `Theme::popup_search_foreground`: the search field takes the popover's colour, see above.
- The timers of the switch, checkbox and progress bars: they use `gpui_base::motion`.
- The name of the dialog's close button and the dialog's role and title (hob#32): both are in the
  accessibility tree without a patch. The content that holds the focus needs a role of its own to
  be in the tree, `Role::Group`, not a second `Role::Dialog`.

## Tests

`tests/hob.rs` has tests of these changes. Three are tested in `hob_native`: the search field's
colour (`theme_colors_test.exs`), `Dialog::exit_transition` (`navigation_test.exs`) and
`Input::value_exposed` (`text_input_test.exs`). How to run them: `../gpui-base/PATCHES.md`, with
`-p gpui-component`. The crate's own unit tests read files of the gpui-kit repository: `themes/`
and `examples/fixtures/` two levels above this directory, `assets/` and `base/` beside it.

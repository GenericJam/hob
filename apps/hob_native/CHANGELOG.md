# Changelog

## Unreleased

### Added

- What is wider than its view has a scrollbar at the bottom (`overflow-x-auto`, `overflow-auto`), to drag and to page
  with. It takes 10 points of the height while there is something to scroll; `<scroll scrollbar={false}>` has none. (#139)
- What scrolls, `<scroll>` or an element with `overflow-y-auto`, can be scrolled with the keyboard: arrows, Page Up
  and Down, Home, End, and Space once it has the focus. Tab stops at it if it has more than it shows and nothing in it
  takes the focus. A menu item, shortcut or command of the app on one of these keys goes first. (#140, #188)
- `Hob.Native.GPUI` draws an app light or dark as the system is, from its first picture, and looks up the
  named colours of `Hob.Theme` as it draws. The title bar the system draws goes with it, on Windows also
  against the system's mode and at once. (GenericJam/hob#109)
- `Hob.Display.Native` takes `theme: :system`, also in `set_theme/2`, and `theme_colors` has `card`, `accent`
  and, as another name for `danger`, `destructive`. (GenericJam/hob#109)
- `Hob.Native.GPUI` shows the windows of `Hob.Windows`. Each has a native event queue of its own,
  and its process is told when events wait: hob polls nothing. Two idle windows need about a seventh
  of the processor time they need under `Hob.Runtime`. Its docs list what is still missing there.
  (GenericJam/hob#12)
- The inspector sees and drives the windows of `Hob.Native.GPUI`, screenshots included.
  (GenericJam/hob#66)
- These windows show pictures (`Hob.Picture`) and streams (`Hob.Stream.open/2`), and are drawn at the
  user's text size. `Hob.Native.GPUI.pictures/0` says how many pictures there are and how much
  memory they take. (#64)
- On macOS a `Hob.Window` is asked before the user logs out, restarts or shuts down, and one that stays keeps
  the session open. Quit in the Dock asks too. Before, both ended the app without asking. (#94)

### Changed

- `<img raster={...}>` with a `Hob.Raster` makes the image once for each tree. It made it again for
  each frame drawn, on the thread that draws. (#64)
- While no window shows a stream its frames aren't decoded. The latest one waits. (#64)

### Fixed

- What scrolls and has a border shows its content to the end. As much as the border takes stayed out of reach, for
  the wheel, the keys, the scrollbar and `scroll_to`. `phx-scroll` reports the height without the border. (#223)
- What scrolls and has padding no longer scrolls, or shows a scrollbar, when all of its content fits. (#223)
- On Linux `on_paste` gives the files that were copied in a file manager, as `paths`, as on macOS and Windows. They came
  as a text at most. Tried on X11; on Wayland it is written the same way and wasn't tried. (#100)
- A list of files that is dropped over Wayland has the limits that one over X11 has, and a name in it that isn't
  UTF-8 needn't be escaped. Written without having been tried there. (#100)
- Copied files without a text beside them are pasted into a field with each name on a line of its own. They had
  nothing between them. (#100)
- Screen readers say which item of how many it is, "11 of 60", in `virtual_list`, `virtual_collection`, `code_viewer`
  and `tree`. VoiceOver counted only the items that were drawn. On Windows and Linux lines and tree items
  said one number too many, and lists and collections said none. A tree on Windows still says no total (#233). (#230)
- VoiceOver says the title of a dialog as it opens. It said only what is in it. (#9)
- What screen readers are told: a `UI.radio_group` is a radio group and no longer just a group, a `UI.slider` is said
  once and no longer stands in a group with the same name, a popover has its `label`, and a menu that is open isn't in
  a dialog without a name. (#33)
- A `UI.data_table` and a `UI.code_viewer` that are wider than their view: (#189)
  - their scrollbar at the bottom shows how far they are scrolled. It went away to the left with the content;
  - where the system hides scrollbars until somebody scrolls, it shows then. It never did for the wheel;
  - scrolled to the right, the wheel scrolls them sideways over their right part too. It did nothing there.
- The inspector names the scrollbar at the bottom of a `UI.data_table` and a `UI.code_viewer` (`thumb_x`) whenever it
  shows. With `scrollbar="always"` a table's always does, drawn as the one at the right: it was gone when nothing scrolled. (#189)
- The inspector gives the place and size of an element with its border, as `getBoundingClientRect` in a browser. A
  box of 100 by 40 with `border-2` was 96 by 36. (#149)
- VoiceOver says "expanded" and "collapsed" when a section of an accordion is opened or closed with the
  keyboard. It was silent, as its cursor is on the heading around the button and hob told it of the button only. (#33)
- VoiceOver says that a heading is one, and its level. hob gave it a role that macOS doesn't have. (#33)
- On macOS the inspector scrolls a window that others cover. It said that the list hadn't moved: the window had
  scrolled, and nothing drew it. So an agent can go on while a person works in another program. (#194)
- On macOS the key of a menu item that is disabled, or no longer there, does what it does without the menu: an
  arrow key scrolls, and the window's own shortcut is heard. It did nothing, in every window, until the app was
  started again. (#194)
- On macOS a checked item of a menu that hob draws has the mark by which VoiceOver says that it is checked, as the items of
  the system's menus have. The inspector said of it that it wasn't checked. It also
  says which item the keyboard is on (`selected`). (#33)
- A `UI.combobox` tells screen readers its name and what is chosen, as a `UI.select` does. The focus was on a
  combobox without either, in a group with the name. The inspector can give it the focus. (#33)
- The name that a button, a link or a row takes from the text in it leaves out what is `invisible`, as what is
  `hidden`. A screen reader read it out. What its group makes visible stays in. (#33)
- A row of a `UI.data_table` has a name for screen readers, the text in its cells. With the arrow keys the focus is on
  the row, and nothing said which one. (#33)
- The inspector has the buttons that a `UI.input` draws itself: "Show password" and "Hide password" of one with
  `masked`, and "Clear" of one with `cleanable`. Agents had to click them by position. (#51)
- On macOS VoiceOver is told whether an accordion's section, a tree's branch, or what a button opens, such as
  a menu or a popover, is open, and when that changes. (#75)
- On Linux a change between light and dark isn't lost that comes while the desktop still answers the app's first
  questions. (GenericJam/hob#109)
- The ring around what has the focus has a contrast of 3 to 1 or more in both modes. Around a checkbox, a
  button or a slider it had under 2 to 1, and the keyboard's blue one 2.5 to 1 on white. Both are darker in the
  light theme, the first isn't half clear any more, and the keyboard's is another blue in the dark.
  Marked rich text has the theme's `selection`, and what hangs at the pointer while you drag an item its
  `primary`. An app of `Hob.View` looks a little different too. (GenericJam/hob#109)
- A `Hob.Window` with a control on a host without controls names the control and the setting.
  `Hob.Windows.open/5` returned `{:error, :invalid_tree}`. (#83)
- On Linux (X11) all files of a drop arrive. Of a long list only the first 4 KB did, some 60 files, the
  last with its name cut off, and nothing of a list that the other program sent in pieces. (#63)
- A program that drags something over a window on Linux (X11) can't fill the app's memory, stop its drops
  for good or pass a text off as files. At most 100,000 files and 16 MiB are read, within 10 seconds, and only from
  the program whose drag it is. (#63)
- A `UI.virtual_collection` with `alignment="bottom"` tells the rows on the screen in `on_range` and
  `phx-range`. It told an empty range, such as 40 to 40 of 40 items, so a chat couldn't load older messages.
  A collection whose items don't fill it no longer tells one more than it has when somebody
  scrolls, and after a scroll the rows before it aren't told first. (#104)
- A list asks for its rows again when its `phx-range` has another name, and places (`phx-bounds-change`,
  `phx-scroll` and those of a `text_surface`) are told again. (#63)
- On Linux no text with a zero byte is handed to AT-SPI, where it ended accessibility for the whole app.
  In a `text_surface`, whose document stays as it is, a screen reader gets a space for it. Pasted into a field
  it becomes `\uFFFD`.
- A `text_surface` that gets another `Hob.Text.Buffer` under the same ID shows it, and what is typed goes into
  it. It could go on showing the old text, and every edit still went into the old buffer: so it did after a
  crash of the window's process. With the same text the caret and the scroll position stay. (#128)
- A `text_surface` shows what the app changes with `Hob.Text.Buffer.transact/2`, `undo/2` and `redo/2`. It
  passed over that, and the next letter typed undid it. (#128)
- What somebody types into a `text_surface` while the app edits the same text stays, and so does the app's edit.
  A letter typed before the edit was drawn was lost. An edit of the app's is drawn by itself, also if no
  assign of the window changed.
- An edit of the app's in a `text_surface` no longer takes back an arrow key pressed just before, and no longer
  scrolls a reader to the caret: what is in view stays there.
- What is typed into one `text_surface` is drawn in the others with the same buffer, and each keeps its own
  caret. They showed the old text until something else drew them.

## 0.1.0-rc.2 - 2026-12-31

### Changed

- The default host is `:gpui_component`, which draws the controls of `hob_components`. It was
  `:vanilla`, about 5 MB smaller to download; an app without controls can still choose it. (#71)

### Fixed

- Opening or updating a window with a control on a host without controls names the control and the
  setting. It raised a bare "argument error". (#71)
- `UI.pan_zoom` shows its content fitted as soon as it appears. In a viewport smaller than the window
  the content was too large and off to one side until something else drew the window again.
- The inspector finds a virtual list, a data table or a tree as soon as it is drawn. Now and then it
  recorded one without a size, and `aria_snapshot` and `click` missed it until the next draw. (#33)
- The inspector finds and clicks a control that is directly in the trigger or the content of a popover,
  a menu, a tooltip or a dialog, such as the button that opens a menu. (#33)

## 0.1.0-rc.1 - 2026-12-31

### Changed

- gpui 0.3.0 and gpui-component 1.2.0, the official crates. Building from source needs
  Rust 1.100. (#6) With them:
  - screen readers get a single-line `UI.input`'s text with the place of each character;
  - in an app with colours of its own, text typed in a combobox's search field always has
    the popover's text colour. Without a `popover_foreground` it took the colour of the text
    around the combobox;
  - a single-line `UI.input` shows a value without its line breaks and tabs. The app's value
    keeps them until the user edits the field;
  - in a multi-line field, Ctrl+Alt+Up and Down (or Shift+Alt) add a cursor above or below;
  - sliders, tabs and accordion headers can be reached with Tab;
  - components look a little different: the labels of buttons, checkboxes, switches and radios
    are 14 px (were 16), fields and buttons have no shadow, an accordion is one card, and the
    focus ring, links and the dark theme's progress bar have other colours.
- On Linux, `GPUI_HEADLESS` in the environment means nothing to an app: `HOB_HEADLESS=1`
  is the way to run one off the screen.

- `Hob.Display.Native.set_menus/2` refuses a name, label, command or shortcut with a tab
  or line break in it, or that isn't UTF-8, with `{:error, {:invalid_menu_text, text}}`.
  Tabs and line breaks became spaces, so choosing such an item sent another command; text
  that isn't UTF-8 stopped the display.

### Security

- On Linux: zbus 5.19.2 and 6.10.0 and zvariant 5.15.2, the libraries the native code talks to
  D-Bus with (screen readers, portals, the keyring). With the versions before, a message from
  another program could cut an app off from D-Bus, use up its memory or make it panic
  (RUSTSEC-2026-0724, RUSTSEC-2026-0740, RUSTSEC-2026-0741).

### Added

- `HOB_DISPLAY=2` opens the windows of a development build on the second display.
- macOS no longer slows the Erlang VM down while the app's windows are covered or hidden
  (App Nap): a process that wakes up every second was up to 28 seconds late. The Mac still
  goes to sleep by itself. `config :hob, app_nap: true` allows it again
  (`Hob.Display.Native.app_nap?/0`). (#41)

- `THIRD_PARTY_NOTICES.md` in `priv` and in the precompiled archives: the licences of
  everything in the native library and of the Elixir packages hob needs. The release of an
  app carries it. (GenericJam/hob#3)

- Optional small application icon support (`priv/branding/icon-small.png`) (#76):
  `AppIcon::decode`, `package`, `set_app_icon`, and `package_app_icon` accept an
  optional small icon path used for every size of 32 px and below (runtime rendering
  including Windows `ICON_SMALL`/`ICON_BIG` at each DPI, Windows `.ico` 16/24/32,
  macOS `.icns` `icp4`/`icp5`/`ic11`, and Linux hicolor 16/32); sizes above 32 px and
  builds without a small icon use the master artwork unchanged.
  `Hob.Display.Native` resolves and passes `Hob.Application.Icon.small_file/2`.

- Injected input includes an input method's composition (`Hob.Inspector.compose/4`):
  `compose_mark` (text and its selection, UTF-16), `compose_commit`, `compose_keep` and
  `compose_cancel` make the edits the platform's input method makes in the focused
  input's input handler (`replace_and_mark_text_in_range`, `replace_text_in_range`),
  through a vendored-gpui patch (`Window::with_input_handler`), on every platform and
  headless. Nothing focused that takes text fails with `no_text_input`. Real input
  methods' edits are observed for the recorder as `compose` inputs
  (`gpui::observe_platform_ime`); X11's and Wayland's commit of a dead key's character,
  which the key down ending it already typed, is not recorded twice. `<text_input>`
  sends no `phx-change` for marked text, as `UI.input` and `text_surface` didn't: the
  composition's end sends the text it left (a cancelled one, nothing), as LiveView in a
  browser; it used to send each marked update. While text is being composed, a
  `<text_input>` or `UI.input` the view renders with the value it last had keeps the
  composition (a `UI.input` lost it to its next frame), the inspector's `value` of a
  `UI.input` includes the marked text, and a `text_surface` reports no selection change
  until it ends; a `text_surface` is in the inspector's layout under its id. (#56)
- Window states (#57): `inject_input` kinds `minimize`, `restore`, `maximize`,
  `unmaximize`, `fullscreen`, `exit_fullscreen`, `place` and `display_scale`, through
  the platform window (macOS AppKit, Windows `ShowWindow` / `SetWindowPos`, X11 the
  window manager and `ConfigureWindow`, Wayland `xdg_toplevel`), simulated on headless
  windows; `inspect_window` reports `minimized`, `maximized`, `fullscreen`, `display`,
  `displays` and `scale_simulated`; a window whose state changes sends `:window_state`
  to a root view with the `:state` lifecycle. The display scale simulation reaches each
  window as the platform's own change would: macOS screens answer `backingScaleFactor`
  with it, Windows windows get `WM_DPICHANGED`, and gpui_linux's X11 and Wayland windows
  take it (`gpui_linux::simulate_scale_factor`, a patch in `native/compat/gpui_linux`).
- Gestures (#58): `inject_input` kind `touch` (a finger on a touch screen, which GPUI
  makes a tap or a pan) and `scroll` steps with a phase (a two-finger trackpad swipe);
  the recorder observes touches and the time of each input.

### Fixed

- Windows: windows are drawn at the scale of the display they are on. On a display at more
  than 100 % they were drawn at 100 % and stretched, so everything was blurry. An app packaged
  with a manifest that says something about DPI keeps what it says. (#40) With it:
  - the minimum size a window got from the UI scale follows it to a display of another scale;
  - `Hob.Inspector.move_window/3` and headless windows get to the right place on a display
    whose scale isn't the first one's.
- Windows: a headless window takes the size it is given by `Hob.Inspector.resize/3`, or by being
  maximized or made fullscreen. It kept drawing at the old one. (#59)
- Text in the default themes is readable: at least 4.5 to 1 against its background, as WCAG
  asks. The danger, warning, success and info buttons had 1.5 to 2.9 in the light theme, table
  headings 2.5 in the dark one. Those colours look darker now, or lighter in the dark. (#36)
- Building from source says which Rust it needs, 1.100, instead of failing inside a crate of
  gpui's. With rustup, the package makes it use the right one by itself.
- `Hob.Inspector.windows/1` and `displays/1` on a Mac with several displays give places in the
  points all displays share. They were counted from the corner of each display, so
  `move_window/3` couldn't reach another one.
- Screen readers get an open dialog, by its title, with the keyboard focus in it, and its
  close button has a name. On macOS the dialog wasn't there and the focus was on nothing.
- macOS gives screen readers the element with the keyboard focus. It gave them the window.
- A build made with `HOB_SKIP_NATIVE=1` stayed without the native library when the variable was
  gone, and every native call answered `:native_backend_unavailable`. `mix compile` now builds
  again when `HOB_SKIP_NATIVE`, `HOB_BUILD_FROM_SOURCE` or `HOB_NATIVE_HOST` asks for something else.
- Masked `UI.input` values are never stored in `input_values`, never returned in layout
  snapshots, never copied or cut to the clipboard (shortcuts and context menu do nothing,
  leaving text and clipboard untouched), and never leave native `record.rs` (only
  navigation/submit/F keys without Alt and Cmd/Ctrl shortcuts without Alt stay; Option,
  AltGr, dead keys, Shift combos, and IME text are cleared); masked input events carry
  the internal `masked` wire marker so `Hob.Inspector` redacts them. (#127)
- Dialog inspection allocates a unique layer per dialog root, sets each dialog content
  view's absolute tree base, publishes the content and matching-generation dialog layers
  once per window frame, drops stale-generation animating-out dialogs, and clears a
  dropped dialog root's stored `input_values`. (#127)
- Separated `ElementRenderContext.tree_index` from `next_element_id` so GPUI element IDs
  and input keys no longer depend on inspector tree positions. (#127)
- Replaced prefix-based `input_values` pruning in `virtual_list`, `tree`, `data_table`,
  `virtual_collection`, and `ElixirRoot` with exact-key removal so sibling collections
  whose ids share a prefix (`items` vs `items-2`) keep their input values; closing a
  window on either close path clears its per-window `input_values`, `text_fields`, and
  `focus_handles`. (#127)
- Replacing or dropping a raster resource redraws its windows, so a window cannot
  present an older scene that uses the freed texture, which could crash the app. (#125)
- macOS desktop tests recover focus from covering applications before sending real OS
  input and use stable logical content bounds while a window animates open. (#118)
- `<scroll>` emits an AccessKit scroll container and preserves its author id, including
  animated containers and explicit role overrides (#120). On macOS it uses an exposed
  group because the pinned adapter maps the scroll-view role to `AXUnknown`.

- The accessibility desktop fixtures pin the light component theme to match their
  white surfaces (#111); the contrast regression covers a preceding dark-themed
  runtime and a hovered enabled button instead of depending on test order or pointer
  position.
- Disabled `UI.input` wrappers now mark their exposed AccessKit node disabled (#119).
  Text-run children and selection support are preserved; masked and empty fields are
  covered too, and the state clears when the input is re-enabled.

- The trace-video desktop regression waits for each visible counter state to be sampled
  before advancing and checks those states in the encoded animation in order (#112),
  instead of assuming fixed-rate video records every fast command.
- Text inputs expose AccessKit `Role::TextRun` children (one per paragraph, with UTF-8
  `character_lengths` counting CRLF as a single 2-byte character; positions, widths and
  word starts omitted) and a `TextSelection` for the caret or selection while
  accessibility is active (`gpui-component` patch in `src/input/a11y.rs`, `mod.rs`,
  `state.rs`, `input.rs`, reused on `UI.input`'s wrapper in
  `src/element/component/form.rs`), so `accesskit_atspi_common` 0.18.1 registers the
  AT-SPI `Text` interface and Linux screen readers can read text fields' values and
  follow the caret. Masked inputs and `Role::PasswordInput` expose none. (#108)
- A `UI.input` or `text_surface` places the caret (or selection) an input method gives
  with marked text within that text, as macOS and Windows input methods mean it; it
  landed elsewhere in the document, possibly inside a character (gpui-component patch).
  (#56)
- Plain text reaches screen readers (#102). With a screen reader connected, each text
  run (`<text>`, or text inside an element) is an AccessKit label whose value is its
  text, whitespace collapsed: UI Automation exposes it as Text, AT-SPI as a label and
  macOS as static text. Headings, status lines, field labels and validation messages
  had no node at all, though the inspector's `aria_snapshot` listed them. Text the
  name of the node around it already says (a `<button>`, heading or status named by
  its text, a `UI.button` or `UI.checkbox` by its label) gets no node, so it isn't read
  twice, and `aria_snapshot` leaves out the same text. Items of `UI.virtual_list`,
  `UI.tree` and `UI.virtual_collection` are named by their text, as the inspector
  names them. A text node's id comes from its place in the template, so it stays the
  same across re-renders. Without a screen reader connected nothing changes.

## 0.2.0-carascan.1 - 2026-12-19

### Fixed

- A visible window other windows cover entirely (the terminal or editor driving the app,
  or on another macOS Space) is read and acted on by the inspector: macOS draws no frames
  for it, nor does X11 for a window without the Composite extension, so every read of it
  failed saying it hadn't drawn its latest change. While a frame of it is waited for
  (the inspector's reads and actions, `GPUI.Display.Native.await_frame/3`, the clock) it
  now draws as if uncovered. A minimized or hidden window still draws nothing, and reads
  of it still fail saying so. (#54)
- Nested `flex flex-col` containers lay out in time proportional to their depth. Each
  level used to double the layout time (18 levels took over a second; 21 timed out), from
  the layout engine's cache (Taffy 0.13), now patched with Taffy 0.14's fix.
- The keyboard focus ring (clickable containers, sidebar items, tabs, rich text with
  links) no longer moves the element's content or changes its size: it is a 2-point ring
  inside the element over its background instead of a 2-point border. An element's own
  `focus-visible:` style replaces it.
- A scrolled `<scroll>`'s `phx-bounds-change` and inspector bounds are its own, no longer
  moved by its scroll offset, and the components inside it (`UI.button`, `UI.input`, …)
  are inspected where they are drawn, not where they would be unscrolled.
- `GPUI.Stream.await_presented/3` returns once GPUI has finished drawing the stream
  frame (its layout and scene), so the window's layout (`GPUI.Runtime.inspect_layout/2`,
  the inspector) and screenshots are that frame's. Before, it returned as the window
  began drawing it, and a layout read right after could be the previous frame's (#33).
  `GPUI.Stream.stats/1`'s `shown` likewise names a frame a finished draw showed.
- A window's layout (`GPUI.Display.Native.inspect_layout/2`) names the tree its frame
  drew: the `generation` `update_window` and `open_window` now return for each tree,
  and that tree (`:tree`; the display keeps every tree since the one the last layout
  read drew, at most 64 a window). The inspector pairs them exactly, so it reads a
  window whose view changes every frame correctly instead of giving up or matching a
  layout to a later tree. A dialog that closed (its content still mounted) no longer
  leaves its last content in the window's layout.
- X11 reports a key's auto-repeat as a held key down (XKB detectable auto-repeat), as
  macOS, Windows and Wayland do, so a window shortcut with `repeat: false` runs once per
  physical press and a repeating one is flagged `repeat: true`; before, one held Space
  sent a new press per repeat (47 scans in 2 s). A quick second press of a key, its
  release and press under 20 ms apart, is a press too, not read as the key held, and so
  is the next press of a key that was down when a shortcut closed its window, or whose
  release came right before another key's. A key held down while the focus goes to
  another window and back stays held, rather than its next repeat reading as a new
  press. (#38)
- Under X11 with no window manager (Xvfb), a newly shown window gets the input focus
  as a window manager would give it, so it is active and its focus events fire without
  the inspector's `activate`. Headless windows are never shown and never get it. A
  window manager counts as running when it owns the root window (SubstructureRedirect)
  or its EWMH supporting window is alive, not when the root merely lists
  `_NET_ACTIVE_WINDOW`: under one without EWMH (as twm) the app leaves the focus to it
  and asks it to activate windows, and one that crashed leaving its properties behind
  no longer stops windows getting the focus. (#37)
- Observed real input (the recorder's) marks a held key's auto-repeats `held` and
  reports key releases (`"key_up"`), so a recorded hold replays as the keyboard sent it:
  one press, its repeats as repeats, its release. (#38)
- A controlled `UI.input` (and select, combobox, slider, popover, dialog and dropdown
  menu) shows the value the view renders after handling an edit, also when the view
  answers with its previous value to refuse or normalise it. Renders drawn before the
  view saw an edit still leave the edit alone.
- A controlled update to a focused `UI.input` replaces only the text that changed: the
  caret stays where it was (moved with the text around it) and the change can be undone
  with the typing around it, instead of the caret jumping to the start and undo being
  cleared.
- Changing a focused multi-line `UI.input`'s `min_lines`, `max_lines`, `submit_policy`
  or `newlines` keeps the focus without sending `phx-blur` and `phx-focus`.
- Enter in a dialog no longer closes it: an input's `phx-submit` (or a focused button)
  handles it once and the dialog stays open until the app closes it. Escape, the close
  button and the overlay still dismiss it.
- Focus asked for (`focus_request`) in the same render that closes a dialog or menu
  stays there; the dialog no longer moves it back to where it opened from.
- A click reaches only the innermost element with `phx-click`, as in LiveView: a button
  inside a clickable row no longer clicks the row too. This is the element the
  inspector's `at` reports as the click handler.
- A `<text_input>` with an `id` keeps its focus, caret and pending edits when elements
  are added or removed above it.
- `<text_input>`: the placeholder is drawn in the input's text colour, faded, so it shows
  on dark backgrounds; `text-center` / `text-right` align the text, and the caret,
  selection, pointer and IME positions follow it. Cmd-Left / Cmd-Right (and Shift to
  select, also Shift-Home / Shift-End) move to the start and end.
- A `w-*`, `min-w-*` or `max-w-*` class on `UI.input`, `UI.select` or `UI.combobox` sizes
  the whole control: its layout slot, and the bounds and click point the inspector
  reports, are the visible box instead of the parent's width. The control can be
  targeted by id in `GPUI.Test` native tests (`bounds/2`, `click/2`).
- A text field's context menu (right-click: Cut, Copy, Paste, Select All) no longer
  blocks a headless or inspector-driven app on macOS and Windows: there it is drawn in
  the window, as on Linux, instead of by the operating system, whose menu loop held every
  command until a person closed it. Drawn popup menus (also dropdown menus' panels) are
  in the inspector's layout as a `menu` with `menuitem`s, which `click` chooses and
  Escape closes.
- `GPUI.Test` native sessions bind the `<text_input>` keys (Backspace, Delete, arrows,
  Home / End, copy and paste) as the runtime does, and find a `<text_input>` by its id
  for `click/2` and `bounds/2`.
- A window growing to its minimum size at a new UI scale leaves the room a window opening
  there does (an 8-point margin all round and 40 points for a system title bar), instead
  of filling the work area: on a 1280x800 Xvfb, a window opened at 1264x744 at a UI
  scale of 1.5 grew to 1280x800 at (0, 0) at 2.0. One that has to move goes back 8
  points in from the edges it crossed.
- A window the UI scale grew goes back to the size and place it had before (cut to the
  work area only if it no longer fits there) when the scale drops, unless the user
  resized or moved it since: a 1280x800 window with a 900x600 minimum grew to 1800x1200
  at a scale of 2 and stayed that size back at 1. Growth is still only to the scaled
  minimum. The system resizing it in place for a new display scale (DPI) doesn't count
  as the user's change (dragging it to another screen does), and scale changes faster
  than macOS and Windows apply them end at the last one's size.
- A window opens with its frame centered vertically in the work area as each platform
  places it: on X11 without a window manager (no title bar) its content is centered (it
  opened at y=8 with 48 points left below on a 1280x800 Xvfb), and on Windows, where
  GPUI spreads the frame evenly around the bounds a window opens with, the bounds move
  down by half the title bar so the frame, not the content, is centered.
- The inspector's `windows` reports where an X11 window is now (`screen.x`/`y` as the X
  server and `xwininfo` have the content's top-left corner), not where it opened: after
  GPUI moved it while growing it, it still read the opening position, and it was 2
  pixels left of the window from the start.

### Added

- `GPUI.Native.NIF` loads the carascan fork's precompiled NIFs, from GenericJam/gpui
  releases, when the checksum manifest has this version's archive for the target and
  variant (`-inspect` outside `MIX_ENV=prod`/`release`) and the native sources (the
  crates and the workspace's `Cargo.lock`, `Cargo.toml`, `.cargo/config.toml` and
  `rust-toolchain.toml`) match `native-sources.sha256`. A source checkout,
  `GPUI_BUILD_FROM_SOURCE=1` or RustlerPrecompiled's force-build settings build from
  source, as does `ZED_HEADLESS=1`, whose build is now named `headless`.
  `GPUI.Native.NIF.precompiled/0` names the artifact it loaded. The upstream v0.2.0
  checksum manifest is gone: the fork has published no release yet.
- The `native_build` NIF describes the loaded library: its `GPUI.Native.NIF` variant,
  cargo features and profile, the crate directory it was built in, the commit of the
  gpui checkout it was built in (`git describe --always --dirty`, passed in by
  `GPUI.Native.NIF` when that checkout's repository tracks the crate), and the file the
  operating system loaded it from with its modification time, both read when it loads.
  The inspector's `health` reports it.
- `inspect_window` reports the window's native handle, the process id, its DPI (Windows:
  `GetDpiForWindow`), the application icon it shows (Windows: the big and small icon read
  back with `WM_GETICON`) and the application id the platform applied (Windows: the
  process's explicit AppUserModelID read back with
  `GetCurrentProcessExplicitAppUserModelID`, which `App::set_app_identity` sets before the
  first window opens; Linux: the identity's `WM_CLASS` / `app_id`; macOS: the bundle
  identifier).
- Containers apply state styles (`states`, `group`, `visibility`) through gpui's own
  hover, active, focus and focus-visible styles; focus-within follows the focus inside
  the element (CSS's, where gpui's `in_focus` is the reverse) without a click on the
  element taking the focus. The inspector records which states hold for elements with
  state styles, keyboard controls and groups.
- Both hosts render `<scroll>`'s scrollbar (a gutter while the content overflows, thumb
  drag, paging on the track), its `phx-scroll` reports and its `scroll_request` /
  `scroll_top` / `scroll_to`, keeping its offset in the window's element state.
  `GPUI.Test.scroll/3` targets a scroll container by its id.
- The `:gpui_component` host renders `UI.pan_zoom` (wheel and drag panning, pinch,
  Ctrl/Cmd + wheel and double-click zooming around the pointer). The display takes
  trackpad pinches from the inspector (`inject_input` kind `"pinch"`) and observes a
  person's pinches for the recorder.
- Radios built from generic elements (`accessibility_role="radio"` with an `id` and
  `phx-click`, such as the `<button>`s of a segmented control) inside an
  `accessibility_role="group"` are one radio group: one Tab stop at the checked radio,
  arrow keys click the next or previous enabled one, the focus follows the check.
  A `<button>` keeps the role its template gives it.
- `UI.button` registers its focus handle under its id and records the `focus` feature, so
  the inspector focuses it by id and `tab_order` / `a11y_audit` identify its Tab stop
  (vendored gpui-component `Button::focus_handle`).
- One-off announcements (`GPUI.Runtime.announce/4`): a live node of the window's own per
  announcement, announced by AccessKit's macOS, Windows and AT-SPI adapters as it appears.
  Live regions also carry their name as their value, which macOS announces.
- One Esc does one thing: with a `title` tooltip showing it only hides the tooltip; Esc a
  window shortcut handled no longer also releases the keyboard focus.
- Linux X11 without a window manager (Xvfb): activating a window (the inspector's
  `activate`, `GPUI.Display.Native.activate/2`) gives it the input focus itself, so it
  becomes active and element focus changes reach `phx-focus` / `phx-blur`.
- Streamed image resources (`GPUI.Display.Native.open_stream/3`): a pushed frame's
  binary is kept, not copied, until the stream's own decoder thread converts the latest
  one to BGRA (JPEG through zune-jpeg; NV12 and YUY2 as BT.601 limited range) and the
  windows that drew the stream draw again; a window frees the frame image it drew before
  from its texture atlas once its next frame is on screen. Measured headless on an
  Apple M4 Pro, 1280x720 at 30 fps: about 29% of one core for JPEG, 19% for NV12
  and 14% for BGRA (the whole process, rendering included), with steady memory.
- `title` tooltips on native containers: drawn in the window under the element (a
  deferred, window-fitted layer) once the pointer has rested on it or it has had
  keyboard focus for 500 ms of `gpui::animation_clock` time, hidden on leave, press or
  Escape; gpui-component's popover colours (else the window's appearance) at the UI
  scale; an AccessKit `tooltip` node and an inspector record (`tag: "tooltip"`).
- Text runs record `truncated` in the inspector layout when their drawn text is shorter
  than their string; multi-line `UI.input` (gpui-component's auto-grow input with
  `submit_on_enter`) with the `MultilineTextInput` role; the native test op
  `native_test_hover`.
- Real input observation for `GPUI.Inspector.record_start/2`
  (`GPUI.Display.Native.observe_input/2`): presses, releases, wheel turns, keystrokes
  and files dragged in, as the platform delivered them to a visible window, at window
  points with the layout frame they hit; injected input is not observed. The vendored
  gpui gains `observe_platform_input` (compat/gpui/PATCHES.md). System file dialogs a
  person answers are reported through `native_ui(:take_answered)`.
- Each window's frames are timed from its root view's render to the end of its paint,
  the last 4096 kept, and the process's resident memory is read (macOS, Linux, Windows)
  for `GPUI.Inspector.perf/2` (`GPUI.Display.Native.frame_times/3`).
- Crash reports: a native panic, a fatal signal (SIGSEGV, SIGBUS, SIGILL, SIGABRT,
  SIGFPE) or, on Windows, an unhandled exception writes what happened, the thread and a
  backtrace to stderr and to `GPUI_CRASH_DIR` (default `<temp dir>/gpui-crashes`), file
  `gpui-crash-<os pid>-...txt`; the process then dies as it would have. On a fatal
  signal the signal line is written first; its backtrace is best effort (taking it isn't
  signal-safe, so a 5 s watchdog ends the process if it hangs) and the operating
  system's crash report has the authoritative stack. A panic a NIF call recovers from
  (it raises an Elixir error) is no crash: it keeps Rust's one-line message (a backtrace
  with `RUST_BACKTRACE`) and writes no report. Development builds have
  `GPUI.Native.Backend.test_crash/1` to crash on purpose in tests.
- Esc that nothing handles and clicks where nothing takes the focus release keyboard
  focus (unless the window's `release_focus` is off); window-priority shortcuts run
  before a focused control sees their key.
- Radio groups: the keyboard focus follows the check (arrow keys move both; a change the
  app rejects leaves both), Tab enters the group at the checked option (or the first
  enabled one) and leaves it in one press.
- Elements with an `id` (also `UI.input` and `UI.select`) expose it as their
  accessibility id (UI Automation's AutomationId, macOS's AXIdentifier).
- A button, link, heading, tab, checkbox, radio, switch, list or tree item, dialog or
  status without an `accessibility_label` is named by the text inside it, so screen
  readers say "Scan" for `<button>Scan</button>` (before, they got a nameless button).
- Native test sessions read the window's AccessKit tree (`GPUI.Test.aria_snapshot/2`).
  With a screen reader connected, a control whose wrapper and inner element share a focus
  handle (inputs, radio groups) no longer panics debug builds: the inner element is the
  focused node.
- Inspected layouts carry what the accessibility checks need (`GPUI.Inspector.a11y_audit/2`,
  `tab_order/2`): a text run's color, font size and weight in force, a container's or
  text run's own background (a solid color, or `[]` for a gradient or pattern), whether
  anything in the window has keyboard focus (`focus`), and the `focus` feature on
  clickable controls that are Tab stops (buttons, links, checkboxes and the like with a
  role).
- Injected input includes file drags from outside the app (`GPUI.Inspector.drop_files/4`):
  gpui's `FileDropEvent` enter, move, drop and exit, dispatched into the window as
  macOS, Windows and Linux X11 and Wayland deliver a file manager's drag, headless
  windows included. `UI.drop_target` is laid out for the inspector with the
  `file_drop` feature.
- Native displays implement the animation clock (`GPUI.Display.Native.clock/2`,
  `GPUI.Inspector.clock/3`) in every build: gpui's animation elements and springs,
  animated images, the native spinners and `motion_*` transitions, gpui-component's
  transitions, notifications, scrollbar fade and text caret read one process-global
  clock that can be paused, advanced, finished or resumed, and every window redraws
  at the new time. gpui and gpui-component now build from patched copies under
  `native/compat/` (`compat/README.md` lists the changes and how to re-sync them).
- Native hosts capture a window's pixels by rendering its last frame offscreen
  (`GPUI.Runtime.capture_window/3`, `GPUI.Inspector.screenshot/3`) on macOS,
  Windows, and Linux X11 and Wayland, without screen-capture tools or a visible
  window. Linux capture comes from patched copies of Zed's `gpui_linux` and
  `gpui_wgpu` crates shipped under `native/compat/`. Capture needs gpui's
  test-support features, so only development builds have it (any `MIX_ENV` but
  `prod` and `release`); production builds and precompiled artifacts leave it out.
- Inspected layouts include text inputs, and report which element has keyboard
  focus, each text input's current text, and the clip each element is painted in,
  so `GPUI.Inspector` knows what is focused, filled in and scrolled out of view.
  Injected input adds double clicks, window resize and activation, and moving or
  clearing keyboard focus.
- Headless windows: with `GPUI_HEADLESS=1` (or `config :gpui, headless: true`;
  `GPUI.Display.Native.headless?/0`) native windows are real platform windows that are
  never shown (macOS, Linux X11 and Wayland, Windows), never activate the app or take
  focus (no Dock icon on macOS) and never receive the system's mouse or keyboard,
  while layout, `GPUI.Inspector` input, focus, dialogs, menus, resizing, closing and
  development-build screenshots work as with visible windows. Activating a window
  makes it the app's active window without bringing anything forward; system file
  dialogs aren't shown (an unanswered one reads as cancelled), prompts render in the
  window, and the clipboard is the process's own. The inspector's `capabilities`
  reports `headless`. Nothing is handed to the system to open: URLs, files and
  revealed paths open no browser, app or file manager (the inspector's `opened` lists
  them), system notifications aren't posted, and the Dock menu, recent documents and
  URL scheme registrations are left alone.
- `GPUI.Display.Native.open_url/2`, `open_path/2` and `reveal_path/2` hand a URL to its
  handler, a file or folder to its default application, or a path to the file manager.
  While inspected, the display records each for `GPUI.Inspector.opened/2`.
- While inspected (`GPUI_INSPECT=1`), `GPUI.Display.Native.prompt_path/4` takes an
  answer queued with `GPUI.Inspector.file_chooser/3` instead of opening the system
  dialog; with nothing queued, the system dialog opens. The
  display keeps the installed menus for `GPUI.Inspector.menus/2` and `menu/3`.
- `ui_scale:` display option and `GPUI.Display.Native.set_ui_scale/2`: every template
  length, font size and component length is multiplied by the scale (like a browser's
  zoom); positions sent back to the app are divided by it, and the inspector stays in
  window points. A window's `size` and `min_size` are template points too: it opens at
  its size times the scale, and a window smaller than its minimum size at a new scale
  grows to it (on macOS the minimum the system enforces follows; on Windows and Linux it
  stays the one the window opened with). Each window's root view hears
  `handle_info({:ui_scale, scale}, assigns)` when the scale changes.
- `ui_scale: :system` (and `set_ui_scale(display, :system)`) follows the operating
  system's text size setting live: the display starts at it and lays every window out
  again whenever the user changes it. `GPUI.Display.Native.system_text_scale/0` reads
  it: Windows' Text size (`TextScaleFactor`, changes seen through the registry), macOS
  14+'s Accessibility › Display › Text size (seen through its preferences), GNOME's text
  scaling factor or KDE Plasma's font size through the XDG desktop portal (changes seen
  through its `SettingChanged` signal; without a portal `gsettings` or `kdeglobals` is
  read once). Elsewhere it is `1.0`. Under GNOME's X11 session, where GPUI's window scale
  (from `Xft.dpi`) already holds the text scaling factor the session started with, the
  display applies only the rest, so text isn't scaled twice.
- Native displays implement `c:GPUI.Display.environment/2` for the inspector: the
  app's UI scale, a simulated system text size that displays following the system react
  to as to a real change, a simulated light or dark appearance every window reports
  (window `:appearance` events fire as for a system switch; the vendored gpui gains
  `App::simulate_window_appearance`, `compat/gpui/PATCHES.md`), and the clipboard (the
  process's own when headless, the system's otherwise). The operating system's settings
  are never changed.

### Fixed

- A window is never larger than the screen's work area (less taskbars, docks and panels,
  with room for a system title bar) and opens centered in it, on Linux too, where a
  `size(1280, 800)` window at a UI scale of 1.5 opened 1920x1200 at (-318, -200) on a
  1280x800 screen. A window growing to its minimum size at a new UI scale grows only as
  far as its screen holds and moves back onto it (macOS, Windows, X11; on Wayland it
  only grows).
- The minimum size the user can resize a window to follows the UI scale on X11 (the
  window's `WM_NORMAL_HINTS`) and Windows too, not only on macOS; it stayed the one
  the window opened at.
- Linux without a portal reads GNOME's text scaling factor again: inside the BEAM,
  which ignores `SIGCHLD`, `gsettings`' exit status can't be collected, and the answer
  it printed was thrown away (`system_text_scale/0` read `1.0`).
- Linux without a display (neither `DISPLAY` nor `WAYLAND_DISPLAY`), where GPUI runs its
  headless platform and windows draw nothing: the inspector's `capabilities` reports
  `screenshot: false` (`c:GPUI.Display.capture_support/1`), `windows` names the platform
  `headless` instead of `unknown`, and a screenshot fails saying a display is needed
  instead of "render_to_image not implemented".
- The inspector's `windows` reports each window's `size` now (`content_width` /
  `content_height` from `inspect_window`), not the template's opening size.
- A source build on Windows works without `CARGO_BUILD_RUSTC_WRAPPER=""`: the
  repository's `.cargo/config.toml` no longer sets a shell-script `rustc-wrapper`, which
  Windows can't run (it also applied to applications depending on GPUI by path).
- A source build on Windows without Developer Mode loads its NIF: Mix copies `priv`
  into `_build` there instead of linking it, and the renamed
  `gpui_nif_<variant>.dll` now goes into that copy too (it failed with "The specified
  module could not be found").
- A source build checks for `cargo`, and on Windows for the Visual Studio C++ build
  tools, before starting Rustler, and otherwise stops naming what to install (it failed
  with `System.cmd("cargo", …)` `:enoent` or a linker error).
- Builds no longer warn "patch for the non root package will be ignored": the crate's
  `[patch]` tables for source builds of the Hex package moved to
  `native/.cargo/config.toml`, which Cargo reads there and the repository's workspace
  doesn't need.
- A fatal signal another process sent (`kill -SEGV PID`) is reported as sent, with that
  process's id (`sent by process N`), instead of as a fault in the app; macOS reports a
  sent SIGSEGV or SIGBUS as a fault, so there only other signals say so.
- A picture or a panel inside a `rounded-* overflow-hidden` element gets the element's
  rounded corners where it reaches into them (they were square: gpui clips to
  rectangles). The patched gpui keeps the element's inner corner radii while its
  children prepaint and paint, rounds the corners of images and quads that fill them,
  and cuts painted paths (`UI.paint` lines) to the rounded shape; a cached view inside
  paints again when the rounding around it changes (`compat/gpui/PATCHES.md`). Text and
  SVGs are still clipped to the rectangle. `rounded-*` on an `img` rounds the picture
  itself.
- An `img` whose `GPUI.ResourceRef` has no installed resource and no open stream draws
  nothing instead of a dark red "missing resource" box; the display still reports
  `missing_resource`.
- Text wrapping never breaks next to a no-break space (U+00A0, U+202F, U+2007), word
  joiner (U+2060) or non-breaking hyphen, and a line never starts with a separator
  (`·`, `•`, `–`, `—`…): `Saved to Documents\u00A0·\u00A0ready` no longer leaves a
  dangling `·` at the start of a line. CJK text wraps between characters as before.
- `UI.select`: disabled options (gpui-component's list gains
  `ListDelegate::is_item_enabled`, `compat/gpui-component/README.md`); the select's
  focus handle is registered under its id, so the inspector layout reports it focused;
  an open select's options record themselves in the inspector layout as parts of the
  select (`owner`, `tag: "ui_select_option"`, their `value`).
- A `<button>`'s default padding, rounding and cursor are applied before the element's
  own styles, so the template's classes (`px-1`, `py-0`, `rounded-none`…) override them.
- `mix gpui.test.native` started in `apps/gpui_native` says to run it from the
  repository root, with the command (paths made root-relative), before compiling
  anything; it failed compiling a sibling package with an unrelated error.
- Tab into a `text_input` focuses the text field itself, so typing after Tab lands in
  it; it focused a wrapper around the field that no typing reached.
- Shift+Tab leaves a `UI.input`: it stayed on the field, since the field and the wrapper
  giving it its role tracked the same focus handle and gpui counted it as two Tab stops
  (patched in `native/compat/gpui`, `PATCHES.md`).
- The native test harness lets the window draw its own root instead of drawing it a
  second time by hand. Opening a select (or any overlay drawn with `deferred`) in a
  native test no longer crashes the next frame ("ArenaRef after its Arena was cleared").
  `UI.select` is a test target by its id, like buttons, checkboxes and sliders.
- The package ships the workspace `Cargo.lock`, so building the NIF from source
  uses the Zed revision GPUI is tested against instead of Zed's current main
  branch, which no longer has the crates it needs.
- Text inputs select all, copy, cut and paste with Ctrl on Windows and Linux (Cmd
  on macOS); they answered only Cmd everywhere.
- `mix gpui.test.native` runs the deterministic native suite from the repository root;
  it did nothing there. Its harness lays the test window out at the session's size
  (it used the test display's) and moves a drag in steps (one move never started a GPUI
  drag), and buttons, checkboxes and sliders carry their id as test targets.
- Radio groups answer the arrow keys: the next or previous enabled option is checked,
  wrapping and skipping disabled options.
- `mix gpui.test.e2e` on Linux selects Lavapipe for Vulkan as well as GL; with a GPU's
  driver (NVIDIA) the test VM crashed on exit after every test had passed.
- A VM with native windows exits cleanly. When it halts (`System.stop/1`,
  `System.halt/1`, the end of `mix test` or `mix run`), GPUI closes its windows and
  stops before the VM exits, waiting up to 5 seconds (a warning on stderr says when it
  didn't stop in time; `GPUI_TRACE_HALT=1` reports when it did). Its thread used to keep
  drawing while the graphics driver shut down, and on Linux the exit sometimes crashed
  (SIGSEGV or SIGABRT) after every test had passed. `:erlang.halt/2` with `flush: false`
  and a crashing VM skip this step. On Windows the process exit stops GPUI's thread
  before anything else is torn down, so it isn't needed there.

### Compatibility

- Documented that native Windows windows require an interactive desktop session;
  OpenSSH sessions remain suitable for package and NIF validation.

## 0.2.0-rc.2 - 2026-09-03

### Added

- Added precompiled NIFs for Apple silicon macOS and x86-64 Windows MSVC, with
  vanilla and `gpui-component` variants for each platform.

### Compatibility

- Added no-Cargo native-host loading on Apple silicon macOS and x86-64 Windows
  alongside the existing x86-64 GNU/Linux support.

## 0.2.0-rc.1 - 2026-09-02

### Breaking changes

- Extracted native loading from `gpui` into this separately installed package.
- Native builds are complete immutable `:vanilla` or `:gpui_component` hosts;
  `GPUI.Native.Backend.host_info/0` reports the loaded artifact identity.

### Added

- Added separate verified precompiled archives for vanilla and
  `gpui-component` hosts.
- Added source fallback and no-Cargo loading for supported precompiled
  consumers.
- Added native application identity propagation and typed host capability
  inspection.

### Changed

- Native source packages resolve `gpui_core` and `gpui_components` from their
  coordinated Hex package sources while preserving host-specific dependency
  graphs.

### Compatibility

- Precompiled x86-64 Linux hosts target NIF ABI 2.15 and require no GLIBC newer
  than 2.35.

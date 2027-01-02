use crate::*;

#[cfg(feature = "real-gpui")]
pub(crate) type WindowCommandReply = std::sync::mpsc::SyncSender<Result<(), String>>;

#[cfg(feature = "real-gpui")]
pub(crate) type WindowGenerationReply = std::sync::mpsc::SyncSender<Result<u64, String>>;

#[cfg(feature = "real-gpui")]
#[derive(Clone)]
pub(crate) struct CommandBinding {
    id: String,
    shortcut: gpui::KeybindingKeystroke,
    plain_key: bool,
    /// `priority: :window`: the command wins over a focused control's own use of the key
    /// (a focused button's Space / Enter); a focused text field still types it.
    window_priority: bool,
    /// `repeat:`: the key's auto-repeat (the shortcut held down) runs the command again,
    /// reported with `repeat: true`. Off, it runs once per press.
    repeat: bool,
}

#[cfg(feature = "real-gpui")]
impl CommandBinding {
    pub(crate) fn new(id: String, shortcut: String) -> Result<Self, &'static str> {
        if !hob_core::window_codec::valid_command(&id, &shortcut) {
            return Err("invalid_command");
        }
        Self::tagged(id, &shortcut)
    }

    /// A shortcut of a window that has a process (`Hob.Native`). Two may have the same tag, and
    /// which keys can be asked for is checked in Elixir (`Hob.Menu.Shortcut`).
    pub(crate) fn tagged(id: String, shortcut: &str) -> Result<Self, &'static str> {
        let plain_key = hob_core::window_codec::plain_key_shortcut(shortcut);
        let shortcut = crate::input::keystroke(&gpui_keystrokes(shortcut))
            .map_err(|_error| "invalid_command")?;

        Ok(Self {
            id,
            shortcut: gpui::KeybindingKeystroke::from_keystroke(shortcut),
            plain_key,
            window_priority: false,
            repeat: true,
        })
    }

    pub(crate) fn with_window_priority(mut self, window_priority: bool) -> Self {
        self.window_priority = window_priority;
        self
    }

    pub(crate) fn with_repeat(mut self, repeat: bool) -> Self {
        self.repeat = repeat;
        self
    }

    pub(crate) fn matches(&self, keystroke: &gpui::Keystroke) -> bool {
        keystroke.should_match(&self.shortcut)
    }
}

/// A menu item chosen (or its shortcut pressed): reported to the window as the command `id`.
#[cfg(feature = "real-gpui")]
#[derive(Clone, PartialEq, Debug, Default, gpui::Action)]
#[action(namespace = hob, no_json)]
pub(crate) struct MenuCommand {
    pub(crate) id: String,
}

/// One application menu, parsed from `set_menus` lines.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct MenuSpec {
    pub(crate) name: String,
    pub(crate) items: Vec<MenuItemSpec>,
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) enum MenuItemSpec {
    Separator,
    Command {
        label: String,
        id: String,
        shortcut: Option<String>,
    },
}

/// Parses tab-separated menu lines: `menu<TAB>Name`, `item<TAB>Label<TAB>command<TAB>shortcut`
/// (shortcut may be empty) and `separator`. Items belong to the menu above them.
pub(crate) fn parse_menu_lines(lines: &[String]) -> Result<Vec<MenuSpec>, String> {
    let mut menus: Vec<MenuSpec> = Vec::new();
    for line in lines {
        let fields: Vec<&str> = line.split('\t').collect();
        match fields.as_slice() {
            ["menu", name] if !name.is_empty() => menus.push(MenuSpec {
                name: name.to_string(),
                items: Vec::new(),
            }),
            ["separator"] => menus
                .last_mut()
                .ok_or("separator before any menu")?
                .items
                .push(MenuItemSpec::Separator),
            ["item", label, id, shortcut] if !label.is_empty() && !id.is_empty() => {
                if !shortcut.is_empty() && !hob_core::window_codec::valid_command(id, shortcut) {
                    return Err(format!("invalid shortcut {shortcut:?}"));
                }
                menus
                    .last_mut()
                    .ok_or("item before any menu")?
                    .items
                    .push(MenuItemSpec::Command {
                        label: label.to_string(),
                        id: id.to_string(),
                        shortcut: (!shortcut.is_empty()).then(|| shortcut.to_string()),
                    })
            }
            _ => return Err(format!("invalid menu line {line:?}")),
        }
    }
    Ok(menus)
}

/// `primary-z` → GPUI's `secondary-z` (Cmd on macOS, Ctrl elsewhere).
pub(crate) fn gpui_keystrokes(shortcut: &str) -> String {
    shortcut
        .split('-')
        .map(|part| if part == "primary" { "secondary" } else { part })
        .collect::<Vec<_>>()
        .join("-")
}

#[cfg(test)]
mod menu_tests {
    use super::{gpui_keystrokes, parse_menu_lines, MenuItemSpec, MenuSpec};

    #[test]
    fn menu_lines_parse_into_menus() {
        let lines = [
            "menu\tFile",
            "item\tSave as PDF…\texport\tprimary-e",
            "separator",
            "item\tSettings…\tgo_settings\t",
        ]
        .map(String::from);
        assert_eq!(
            parse_menu_lines(&lines).unwrap(),
            vec![MenuSpec {
                name: "File".into(),
                items: vec![
                    MenuItemSpec::Command {
                        label: "Save as PDF…".into(),
                        id: "export".into(),
                        shortcut: Some("primary-e".into())
                    },
                    MenuItemSpec::Separator,
                    MenuItemSpec::Command {
                        label: "Settings…".into(),
                        id: "go_settings".into(),
                        shortcut: None
                    },
                ]
            }]
        );
    }

    #[test]
    fn items_need_a_menu_and_valid_fields() {
        assert!(parse_menu_lines(&["item\tX\tx\t".into()]).is_err());
        assert!(parse_menu_lines(&["menu\tFile".into(), "item\t\tx\t".into()]).is_err());
        assert!(parse_menu_lines(&["bogus".into()]).is_err());
    }

    #[test]
    fn primary_means_the_platform_modifier() {
        assert_eq!(gpui_keystrokes("primary-shift-z"), "secondary-shift-z");
    }
}

/// Whether the text field that has the focus uses this key, so no shortcut may have it.
#[cfg(feature = "real-gpui")]
fn field_keeps(event: &gpui::KeystrokeEvent, window: &gpui::Window, cx: &gpui::App) -> bool {
    // AltGr is Ctrl+Alt on Windows: with Q it types the @ of a German keyboard.
    if event.input_preference == gpui::InputPreference::CharacterInput
        || native_editing_shortcut(&event.keystroke)
    {
        return true;
    }
    let keymap = cx.key_bindings();
    let (bindings, _pending) = keymap
        .borrow()
        .bindings_for_input(std::slice::from_ref(&event.keystroke), &event.context_stack);
    bindings.iter().any(|binding| {
        let action = binding.action();
        edits(action.name()) && window.is_action_available(action, cx)
    })
}

/// Whether an action of the text fields moves the caret, selects or changes text. The others, such as
/// `Search`, leave their key to the window's shortcuts.
#[cfg(feature = "real-gpui")]
fn edits(action: &str) -> bool {
    let Some((namespace, name)) = action.split_once("::") else {
        return false;
    };
    match namespace {
        "hob_input" => true,
        "input" => [
            "AddCursor",
            "Backspace",
            "Copy",
            "Cut",
            "Delete",
            "Indent",
            "Move",
            "Outdent",
            "Paste",
            "Redo",
            "Select",
            "ShowCharacterPalette",
            "Undo",
        ]
        .iter()
        .any(|start| name.starts_with(start)),
        _ => false,
    }
}

/// The editing keys of every text field, those of a field that ignores some of them too.
#[cfg(feature = "real-gpui")]
fn native_editing_shortcut(keystroke: &gpui::Keystroke) -> bool {
    (keystroke.modifiers.platform || keystroke.modifiers.control)
        && !keystroke.modifiers.alt
        && matches!(keystroke.key.as_str(), "a" | "c" | "v" | "x" | "y" | "z")
}

#[cfg(all(test, feature = "real-gpui"))]
mod command_tests {
    use super::{native_editing_shortcut, CommandBinding, WindowState};
    use crate::ElementNode;

    #[test]
    fn primary_shortcuts_use_gpui_platform_matching() {
        let command = CommandBinding::new("refresh".to_string(), "primary-r".to_string())
            .expect("valid command");
        let matching = crate::input::keystroke("secondary-r").expect("valid keystroke");
        let unmodified = gpui::Keystroke::parse("r").expect("valid keystroke");

        assert!(command.matches(&matching));
        assert!(!command.matches(&unmodified));
        assert!(!command.plain_key);
    }

    #[test]
    fn plain_key_shortcuts_match_only_their_exact_modifiers() {
        let rotate =
            CommandBinding::new("rotate".to_string(), "r".to_string()).expect("valid command");
        let extend = CommandBinding::new("extend".to_string(), "shift-down".to_string())
            .expect("valid command");

        assert!(rotate.plain_key);
        assert!(rotate.matches(&gpui::Keystroke::parse("r").unwrap()));
        assert!(!rotate.matches(&crate::input::keystroke("secondary-r").unwrap()));
        assert!(extend.matches(&gpui::Keystroke::parse("shift-down").unwrap()));
        assert!(!extend.matches(&gpui::Keystroke::parse("down").unwrap()));
    }

    #[test]
    fn a_tagged_shortcut_takes_any_tag_and_a_sign_for_its_key() {
        let tag = "\0".repeat(200);
        assert!(CommandBinding::new(tag.clone(), "primary-r".to_string()).is_err());

        for (shortcut, typed) in [("primary-!", "secondary-!"), ("primary--", "secondary--")] {
            let command = CommandBinding::tagged(tag.clone(), shortcut).expect("a shortcut");
            assert!(command.matches(&crate::input::keystroke(typed).unwrap()));
            assert!(!command.plain_key);
        }
        assert!(CommandBinding::tagged(tag, "?").unwrap().plain_key);
        assert!(CommandBinding::tagged("a".into(), "primary-r-s").is_err());
    }

    #[test]
    fn a_frame_brings_its_commands_unless_the_window_is_another_process_s() {
        let bind = |id: &str| CommandBinding::tagged(id.into(), "primary-r").unwrap();
        let state = WindowState::new(ElementNode::empty_root(), vec![bind("first")]);
        let ids = || {
            let commands = state.commands();
            commands
                .iter()
                .map(|command| command.id.clone())
                .collect::<Vec<_>>()
        };
        let frame = |owner, commands: Option<Vec<_>>| {
            let described = commands.map(|commands| (commands, Vec::new()));
            state.replace_frame(owner, ElementNode::empty_root(), described, 0)
        };

        assert!(frame(0, Some(vec![bind("second")])).is_some());
        assert_eq!(ids(), ["second"]);
        assert!(frame(0, None).is_some());
        assert_eq!(ids(), ["second"]);

        let owner = state.next_owner();
        assert!(frame(0, Some(vec![bind("late")])).is_none());
        assert_eq!(ids(), ["second"]);
        assert!(frame(owner, Some(Vec::new())).is_some());
        assert_eq!(ids(), [""; 0]);
    }

    /// A key a new version of the text fields brings has to be decided on: this names it.
    #[cfg(feature = "components")]
    #[gpui::test]
    fn every_action_of_a_text_field_edits_or_is_known_not_to(cx: &mut gpui::TestAppContext) {
        let left = cx.update(|cx| {
            gpui_component::init(cx);
            crate::input::bind_input_keys(cx);
            let keymap = cx.key_bindings();
            let keymap = keymap.borrow();
            keymap
                .bindings()
                .map(|binding| binding.action().name())
                .filter(|name| name.starts_with("input::") || name.starts_with("hob_input::"))
                .filter(|name| !super::edits(name))
                .collect::<std::collections::BTreeSet<_>>()
        });
        assert_eq!(
            left.into_iter().collect::<Vec<_>>(),
            [
                "input::Enter",
                "input::Escape",
                "input::Replace",
                "input::Search",
                "input::SignatureHelpNext",
                "input::SignatureHelpPrevious",
                "input::ToggleCodeActions",
                "input::ToggleSearchRegex",
            ]
        );
    }

    #[test]
    fn function_keys_are_told_from_the_letter() {
        let is_one = |key| super::function_key(&gpui::Keystroke::parse(key).expect("a keystroke"));
        assert!(["f1", "f5", "f12", "f24", "shift-f5"]
            .into_iter()
            .all(is_one));
        assert!(!["f", "5", "enter", "delete", "forward"]
            .into_iter()
            .any(is_one));
    }

    #[test]
    fn native_editing_shortcuts_are_reserved_while_an_input_is_focused() {
        let select_all = gpui::Keystroke::parse("ctrl-a").expect("valid keystroke");
        let refresh = gpui::Keystroke::parse("ctrl-r").expect("valid keystroke");

        assert!(native_editing_shortcut(&select_all));
        assert!(!native_editing_shortcut(&refresh));
    }
}

#[cfg(feature = "real-gpui")]
pub(crate) struct WindowState {
    tree: Mutex<Tree>,
    /// The sequence of the last event the view had handled when it rendered `tree`.
    acknowledged_events: std::sync::atomic::AtomicU64,
    /// The window's tree generation `tree` is (a dialog's content: of the window's tree it
    /// is part of), written with `tree` under its lock: what a frame drawing it drew.
    tree_generation: std::sync::atomic::AtomicU64,
    /// Absolute pre-order tree position of `tree`'s root (0 for a window root, or the
    /// `:ui_dialog_content` node's position for a dialog root), written with `tree`.
    tree_base: std::sync::atomic::AtomicUsize,
    /// Written with `tree` under its lock if the window has a process, whose frames bring new
    /// ones. Else they stay as they were when it opened.
    commands: Mutex<Arc<[CommandBinding]>>,
    /// The menus of a window that has a process, written as the commands are.
    menus: Mutex<Arc<Vec<crate::menus::Menu>>>,
    requested_generation: std::sync::atomic::AtomicU64,
    /// A `Redraw` is on its way: a process that updates its window faster than it is drawn
    /// asks once, so commands don't pile up.
    redraw_asked: std::sync::atomic::AtomicBool,
    /// Counts the processes the window has had (`crate::window_process`), so that a call one of
    /// them left behind can't put its tree over the next one's.
    owner: std::sync::atomic::AtomicU64,
    rendered_generation: std::sync::atomic::AtomicU64,
    scheduled_frame_generation: std::sync::atomic::AtomicU64,
    completed_frame_generation: std::sync::atomic::AtomicU64,
    frame_waiters: Mutex<Vec<(u64, WindowCommandReply)>>,
    next_frame_waiters: Mutex<Vec<(u64, WindowCommandReply)>>,
    /// The decorations the floating window was last sized for (none when it opens: the
    /// requested size is the content's), and the window size a resize for new ones asked
    /// for: until the window has it, frames have the wrong size and complete no frame waits.
    decorations: Mutex<gpui::Edges<gpui::Pixels>>,
    fit_target: Arc<Mutex<Option<gpui::Size<gpui::Pixels>>>>,
    /// Esc nothing else handles, and a click where nothing takes the focus, let go of the
    /// keyboard focus (`release_focus` in the window's spec; on unless turned off).
    release_focus: bool,
    /// Whether the window's process is told if the content is larger than the window
    /// (`crate::overflow`).
    tells_overflow: bool,
    /// Where the window opens, if it was somewhere before (`crate::window_place`).
    opens_at: Option<crate::window_place::OpensAt>,
}

#[cfg(feature = "real-gpui")]
impl WindowState {
    pub(crate) fn new(tree: impl Into<Tree>, commands: Vec<CommandBinding>) -> Self {
        Self {
            tree: Mutex::new(tree.into()),
            acknowledged_events: std::sync::atomic::AtomicU64::new(0),
            tree_generation: std::sync::atomic::AtomicU64::new(1),
            tree_base: std::sync::atomic::AtomicUsize::new(0),
            commands: Mutex::new(commands.into()),
            menus: Mutex::default(),
            requested_generation: std::sync::atomic::AtomicU64::new(1),
            redraw_asked: std::sync::atomic::AtomicBool::new(false),
            owner: std::sync::atomic::AtomicU64::new(0),
            rendered_generation: std::sync::atomic::AtomicU64::new(0),
            scheduled_frame_generation: std::sync::atomic::AtomicU64::new(0),
            completed_frame_generation: std::sync::atomic::AtomicU64::new(0),
            frame_waiters: Mutex::new(Vec::new()),
            next_frame_waiters: Mutex::new(Vec::new()),
            decorations: Mutex::default(),
            fit_target: Arc::default(),
            release_focus: true,
            tells_overflow: false,
            opens_at: None,
        }
    }

    pub(crate) fn with_menus(mut self, menus: Vec<crate::menus::Menu>) -> Self {
        self.menus = Mutex::new(Arc::new(menus));
        self
    }

    pub(crate) fn opening_at(mut self, place: Option<crate::window_place::OpensAt>) -> Self {
        self.opens_at = place;
        self
    }

    pub(crate) fn with_release_focus(mut self, release_focus: bool) -> Self {
        self.release_focus = release_focus;
        self
    }

    pub(crate) fn telling_overflow(mut self, tell: bool) -> Self {
        self.tells_overflow = tell;
        self
    }

    /// Whether a frame of the window is waited for (`await_frame`, `await_frame_after`,
    /// the clock's frames): `crate::covered` draws it meanwhile where the system doesn't.
    #[cfg(any(target_os = "macos", all(target_os = "linux", feature = "desktop")))]
    pub(crate) fn awaits_frame(&self) -> bool {
        [&self.frame_waiters, &self.next_frame_waiters]
            .iter()
            .any(|waiters| waiters.lock().is_ok_and(|waiters| !waiters.is_empty()))
    }

    /// The generation of the first frame prepared after now, for `has_drawn`.
    #[cfg(target_os = "macos")]
    pub(crate) fn next_frame(&self) -> u64 {
        self.scheduled_frame_generation
            .load(std::sync::atomic::Ordering::Acquire)
            + 1
    }

    #[cfg(target_os = "macos")]
    pub(crate) fn has_drawn(&self, frame: u64) -> bool {
        self.completed_frame_generation
            .load(std::sync::atomic::Ordering::Acquire)
            >= frame
    }

    /// Takes the view's latest tree, rendered after it handled the events up to
    /// `acknowledged_events`, as the window's next generation: returns it (None when the
    /// tree's lock is poisoned).
    pub(crate) fn replace_tree(
        &self,
        tree: impl Into<Tree>,
        acknowledged_events: u64,
    ) -> Option<u64> {
        let owner = self.owner.load(std::sync::atomic::Ordering::Acquire);
        self.replace_frame(owner, tree, None, acknowledged_events)
    }

    /// The same for a window that has a process, with the frame's commands: None as well once it
    /// is no longer `owner`'s.
    pub(crate) fn replace_frame(
        &self,
        owner: u64,
        tree: impl Into<Tree>,
        described: Option<(Vec<CommandBinding>, Vec<crate::menus::Menu>)>,
        acknowledged_events: u64,
    ) -> Option<u64> {
        use std::sync::atomic::Ordering;

        let mut current = self.tree.lock().ok()?;
        if self.owner.load(Ordering::Acquire) != owner {
            return None;
        }
        let generation = self.requested_generation.fetch_add(1, Ordering::AcqRel) + 1;
        *current = tree.into();
        if let Some((commands, menus)) = described {
            *self
                .commands
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner) = commands.into();
            let mut current = self
                .menus
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner);
            // The same menus stay the same `Arc`: the bar is only made anew for others.
            if **current != menus {
                *current = Arc::new(menus);
            }
        }
        self.acknowledged_events
            .store(acknowledged_events, Ordering::Release);
        self.tree_generation.store(generation, Ordering::Release);
        Some(generation)
    }

    /// The commands the window has now.
    fn commands(&self) -> Arc<[CommandBinding]> {
        self.commands
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone()
    }

    /// The menus the window has now.
    fn menus(&self) -> Arc<Vec<crate::menus::Menu>> {
        self.menus
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone()
    }

    /// Takes the window from the process that has it. Returns who has it from now on.
    pub(crate) fn next_owner(&self) -> u64 {
        self.owner.fetch_add(1, std::sync::atomic::Ordering::AcqRel) + 1
    }

    /// Which of the processes it has had has the window (`next_owner`).
    pub(crate) fn owner(&self) -> u64 {
        self.owner.load(std::sync::atomic::Ordering::Acquire)
    }

    /// Whether a `Redraw` has to be sent for the tree just replaced: not while one is waiting,
    /// which will draw that tree too.
    pub(crate) fn ask_for_redraw(&self) -> bool {
        !self
            .redraw_asked
            .swap(true, std::sync::atomic::Ordering::AcqRel)
    }

    /// Takes `tree`, part of the window's tree of `generation` (a dialog's content), at
    /// absolute tree position `tree_base`.
    #[cfg(feature = "components")]
    pub(crate) fn set_tree(
        &self,
        tree: ElementNode,
        acknowledged_events: u64,
        generation: u64,
        tree_base: usize,
    ) -> bool {
        use std::sync::atomic::Ordering;

        let Ok(mut current) = self.tree.lock() else {
            return false;
        };
        *current = tree.into();
        self.acknowledged_events
            .store(acknowledged_events, Ordering::Release);
        self.tree_generation.store(generation, Ordering::Release);
        self.tree_base.store(tree_base, Ordering::Release);
        true
    }

    /// The latest tree, as it is for an app that is `dark` or not, the sequence of the last event
    /// its view had handled, its generation and its absolute root position in the window's tree.
    pub(crate) fn tree(&self, dark: bool) -> (ElementNode, u64, u64, usize) {
        use std::sync::atomic::Ordering;

        match self.tree.lock() {
            Ok(tree) => (
                tree.of(dark).clone(),
                self.acknowledged_events(),
                self.tree_generation(),
                self.tree_base.load(Ordering::Acquire),
            ),
            Err(_) => (ElementNode::empty_root(), 0, 0, 0),
        }
    }

    /// The generation of the latest tree.
    pub(crate) fn tree_generation(&self) -> u64 {
        self.tree_generation
            .load(std::sync::atomic::Ordering::Acquire)
    }

    /// The sequence of the last event the view had handled when it rendered the tree.
    pub(crate) fn acknowledged_events(&self) -> u64 {
        self.acknowledged_events
            .load(std::sync::atomic::Ordering::Acquire)
    }
}

#[cfg(feature = "real-gpui")]
pub(crate) type SharedWindow = Arc<WindowState>;

#[cfg(all(feature = "real-gpui", feature = "components"))]
type DialogKeyHandler = Arc<dyn Fn(&gpui::KeyDownEvent, &mut gpui::Window, &mut gpui::App)>;

#[cfg(feature = "real-gpui")]
pub(crate) struct ElixirRoot {
    pub(crate) window_state: SharedWindow,
    pub(crate) runtime: SharedRuntime,
    pub(crate) window_id: u64,
    inspect_layer: u64,
    id_namespace: String,
    /// The tiles of large pictures in this window, from its first draw.
    picture_tiles: Option<crate::picture_tiles::TilesOf>,
    input_entities: HashMap<String, gpui::Entity<NativeTextInput>>,
    tracked_input_ids: HashSet<String>,
    #[cfg(feature = "components")]
    pub(crate) components: crate::element::component_registry::ComponentRegistry,
    command_subscription: Option<gpui::Subscription>,
    priority_subscription: Option<gpui::Subscription>,
    tab_subscription: Option<gpui::Subscription>,
    activation_subscription: Option<gpui::Subscription>,
    appearance_subscription: Option<gpui::Subscription>,
    state_subscriptions: Vec<gpui::Subscription>,
    focus_window: bool,
    blur_window: bool,
    appearance_window: bool,
    /// Whether the root view hears the window's state change (`:state`).
    state_window: bool,
    /// The window's state as last reported (or seen first).
    reported_state: Option<crate::window_state::WindowState>,
    /// For a window with a process: which of its processes was told about the window, and the
    /// place it was told last.
    told: Option<u64>,
    told_place: Option<crate::window_place::Place>,
    /// The mode its process was last told of.
    told_dark: Option<bool>,
    told_overflow: std::rc::Rc<std::cell::Cell<bool>>,
    theme_subscription: Option<gpui::Subscription>,
    /// The window opens where it was before and isn't there yet: where it is now is nothing to
    /// tell.
    on_its_way: bool,
    observe_commands: bool,
    /// Of a dialog's content: the root the dialog is in.
    around: Option<gpui::WeakEntity<ElixirRoot>>,
    #[cfg(feature = "components")]
    dialog_focus: Option<gpui::FocusHandle>,
    /// What screen readers say as the dialog opens and the focus goes to its content.
    #[cfg(feature = "components")]
    dialog_title: gpui::SharedString,
    #[cfg(feature = "components")]
    dialog_key_handler: Option<DialogKeyHandler>,
    /// The in-window menu bar (Windows and Linux; macOS uses the system menu bar).
    #[cfg(feature = "components")]
    pub(crate) menu_bar: Option<gpui::Entity<gpui_component::menu::AppMenuBar>>,
    /// The menus of a window that has a process, as they were shown last.
    shown_menus: Arc<Vec<crate::menus::Menu>>,
    /// The process doesn't answer the close button, and the user is asked what to do.
    pub(crate) question: Option<crate::unanswered::Question>,
}

#[cfg(feature = "real-gpui")]
impl ElixirRoot {
    pub(crate) fn new(
        window_state: SharedWindow,
        runtime: SharedRuntime,
        window_id: u64,
        focus_window: bool,
        blur_window: bool,
        appearance_window: bool,
    ) -> Self {
        let on_its_way = window_state.opens_at.is_some();
        Self {
            window_state,
            runtime,
            window_id,
            inspect_layer: crate::inspect::CONTENT_LAYER,
            id_namespace: "root".to_string(),
            picture_tiles: None,
            input_entities: HashMap::new(),
            tracked_input_ids: HashSet::new(),
            #[cfg(feature = "components")]
            components: crate::element::component_registry::ComponentRegistry::default(),
            command_subscription: None,
            priority_subscription: None,
            tab_subscription: None,
            activation_subscription: None,
            appearance_subscription: None,
            state_subscriptions: Vec::new(),
            focus_window,
            blur_window,
            appearance_window,
            state_window: false,
            reported_state: None,
            told: None,
            told_place: None,
            told_dark: None,
            told_overflow: std::rc::Rc::default(),
            theme_subscription: None,
            on_its_way,
            observe_commands: true,
            around: None,
            #[cfg(feature = "components")]
            dialog_focus: None,
            #[cfg(feature = "components")]
            dialog_title: gpui::SharedString::default(),
            #[cfg(feature = "components")]
            dialog_key_handler: None,
            #[cfg(feature = "components")]
            menu_bar: None,
            shown_menus: Arc::default(),
            question: None,
        }
    }

    /// Has the root view hear the window's state change (`:state`).
    pub(crate) fn reporting_state(mut self, report: bool) -> Self {
        self.state_window = report;
        self
    }

    /// Watches the window's state: GPUI reports a change of its size, place or scale (as
    /// maximizing, fullscreen and a DPI change make) through its bounds and minimizing
    /// through its activation; the inspector checks again after it changes the state or
    /// reads it (`report_window_state`).
    fn observe_window_state(&mut self, window: &mut gpui::Window, cx: &mut gpui::Context<Self>) {
        if !self.state_window || !self.state_subscriptions.is_empty() {
            return;
        }
        self.reported_state = Some(crate::window_state::state(window, cx));
        self.state_subscriptions = vec![
            cx.observe_window_bounds(window, |root, window, cx| {
                if let Some(state) = root.report_window_state(window, cx) {
                    root.report_place(&state, window, cx);
                }
            }),
            cx.observe_window_activation(window, |root, window, cx| {
                root.report_window_state(window, cx);
                if cfg!(target_os = "macos")
                    && root.runtime.own_window.is_some()
                    && window.is_window_active()
                {
                    crate::menus::show_in_system(&root.window_state.menus(), cx);
                }
            }),
        ];
    }

    /// Tells the root view the window's state when it changed since it was last told.
    /// Returns it: asking for it is not free. `None` if the root view doesn't want it.
    pub(crate) fn report_window_state(
        &mut self,
        window: &gpui::Window,
        cx: &gpui::App,
    ) -> Option<crate::window_state::WindowState> {
        if !self.state_window {
            return None;
        }
        let state = crate::window_state::state(window, cx);
        if self.reported_state.replace(state) != Some(state) {
            self.tell_state(state);
        }
        Some(state)
    }

    fn tell_state(&self, state: crate::window_state::WindowState) {
        let _ = push_event(
            &self.runtime,
            NativeEvent::WindowState {
                window_id: self.window_id,
                minimized: state.minimized,
                maximized: state.maximized,
                fullscreen: state.fullscreen,
                display: state.display,
                scale: state.scale as f64,
            },
        );
    }

    /// Tells the window's process where the window is, when that changed since it was told.
    fn report_place(
        &mut self,
        state: &crate::window_state::WindowState,
        window: &gpui::Window,
        cx: &gpui::App,
    ) {
        // Before the first telling nothing is a change.
        if self.told.is_none() || self.on_its_way {
            return;
        }
        let place = self.place(state, window, cx);
        if self.told_place.as_ref() != Some(&place) {
            self.told_place = Some(place.clone());
            let _ = push_event(
                &self.runtime,
                NativeEvent::WindowPlace {
                    window_id: self.window_id,
                    value: place,
                },
            );
        }
    }

    fn place(
        &self,
        state: &crate::window_state::WindowState,
        window: &gpui::Window,
        cx: &gpui::App,
    ) -> crate::window_place::Place {
        let before = self.told_place.as_ref();
        crate::window_place::place(window, cx, state, before)
    }

    /// Once this frame is laid out, tells the process if the content is larger than the window.
    fn tell_overflow_after_frame(
        &self,
        extents: crate::overflow::Extents,
        window: &mut gpui::Window,
    ) {
        let (runtime, window_id) = (self.runtime.clone(), self.window_id);
        let (window_state, told) = (self.window_state.clone(), self.told_overflow.clone());
        let bounds = content_bounds(window);
        window.on_next_frame(move |_window, _cx| {
            // One that is still getting its size has another soon.
            let sized = window_state
                .fit_target
                .lock()
                .is_ok_and(|target| target.is_none());
            let [across, down] = extents.excess(bounds);
            if !sized || told.get() || (across.is_none() && down.is_none()) {
                return;
            }
            let scale = f64::from(runtime.ui_scale());
            let told_of = |excess: crate::overflow::Excess| {
                (
                    f64::from(excess.points) / scale,
                    f64::from(excess.before) / scale,
                    excess.index as u64,
                )
            };
            told.set(true);
            let _ = push_event(
                &runtime,
                NativeEvent::ContentOverflow {
                    window_id,
                    across: across.map(told_of),
                    down: down.map(told_of),
                },
            );
        });
    }

    /// Tells each process the window gets how the window is, once its first tree is drawn: before
    /// that it hears of nothing.
    fn tell_new_process(&mut self, window: &gpui::Window, cx: &gpui::App) {
        let owner = self.window_state.owner();
        if self.runtime.own_window.is_none() || self.told == Some(owner) {
            return;
        }
        let window_id = self.window_id;
        let dark = crate::app_theme::is_dark(cx);
        // Refused while the window waits for its next process.
        if push_event(
            &self.runtime,
            NativeEvent::WindowAppearance { dark, window_id },
        )
        .is_err()
        {
            return;
        }
        self.told_dark = Some(dark);
        let state = crate::window_state::state(window, cx);
        let opens_at = self.window_state.opens_at.as_ref();
        let place = match opens_at.filter(|_| self.told.is_none()) {
            Some(at) => crate::window_place::opening(window, cx, &state, at),
            None => self.place(&state, window, cx),
        };
        self.told = Some(owner);
        self.reported_state = Some(state);
        self.tell_state(state);
        self.told_place = Some(place.clone());
        let _ = push_event(
            &self.runtime,
            NativeEvent::WindowPlace {
                window_id,
                value: place,
            },
        );
    }

    #[cfg(feature = "components")]
    pub(crate) fn new_dialog(
        window_state: SharedWindow,
        runtime: SharedRuntime,
        window_id: u64,
        focus: gpui::FocusHandle,
        key_handler: DialogKeyHandler,
        inspect_layer: u64,
        id_namespace: String,
    ) -> Self {
        let mut root = Self::new(window_state, runtime, window_id, false, false, false);
        root.inspect_layer = inspect_layer;
        root.id_namespace = id_namespace;
        root.observe_commands = false;
        root.dialog_focus = Some(focus);
        root.dialog_key_handler = Some(key_handler);
        root
    }

    /// Names a dialog's content by the dialog's title.
    #[cfg(feature = "components")]
    pub(crate) fn set_dialog_title(&mut self, title: &str, cx: &mut gpui::Context<Self>) {
        if self.dialog_title != title {
            self.dialog_title = title.to_string().into();
            cx.notify();
        }
    }

    /// Names the root a dialog is in.
    #[cfg(feature = "components")]
    pub(crate) fn inside(mut self, around: gpui::WeakEntity<ElixirRoot>) -> Self {
        self.around = Some(around);
        self
    }

    /// The inspector layer this root records into: `CONTENT_LAYER` (0) or its dialog layer.
    fn inspect_layer(&self) -> u64 {
        self.inspect_layer
    }

    fn is_dialog(&self) -> bool {
        self.inspect_layer != crate::inspect::CONTENT_LAYER
    }

    fn retain_inputs(&mut self, active_input_ids: &HashSet<String>) {
        let mut removed = Vec::new();
        self.input_entities.retain(|input_id, _entity| {
            let keep = active_input_ids.contains(input_id);
            if !keep {
                removed.push(input_id.clone());
            }
            keep
        });
        for input_id in &self.tracked_input_ids {
            if !active_input_ids.contains(input_id) {
                removed.push(input_id.clone());
            }
        }
        self.tracked_input_ids = active_input_ids.clone();
        if !removed.is_empty() {
            if let Ok(mut input_values) = self.runtime.input_values.lock() {
                for input_id in removed {
                    input_values.remove(&input_id);
                }
            }
        }
    }

    fn observe_window_activation(
        &mut self,
        window: &mut gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) {
        let has_process = self.runtime.own_window.is_some();
        if self.activation_subscription.is_some()
            || !(self.focus_window || self.blur_window || has_process)
        {
            return;
        }

        let runtime = self.runtime.clone();
        let window_id = self.window_id;
        let focus_window = self.focus_window;
        let blur_window = self.blur_window;
        self.activation_subscription = Some(cx.observe_window_activation(
            window,
            move |_root, window, _cx| {
                if has_process {
                    focus_moved(None);
                }
                let focused = window.is_window_active();
                if (focused && focus_window) || (!focused && blur_window) {
                    let _ = push_event(&runtime, NativeEvent::WindowFocus { focused, window_id });
                }
            },
        ));
    }

    /// Has the app follow the system (`crate::app_theme`). A `Hob.View` that asked for it is told of
    /// the system's appearance once and then of every change; the process of a window of its own
    /// hears what the app shows instead.
    fn observe_window_appearance(
        &mut self,
        window: &mut gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) {
        if self.appearance_subscription.is_some() || self.is_dialog() {
            return;
        }

        let runtime = self.runtime.clone();
        let window_id = self.window_id;
        let report = move |window: &gpui::Window| {
            let dark = crate::app_theme::system_is_dark(window.appearance());
            let _ = push_event(&runtime, NativeEvent::WindowAppearance { dark, window_id });
        };
        let own_window = self.runtime.own_window.is_some();
        let reports = self.appearance_window && !own_window;
        if reports {
            report(window);
        }
        self.appearance_subscription = Some(cx.observe_window_appearance(
            window,
            move |_root, window, cx| {
                // Its colours were met with no error before.
                let _ = crate::app_theme::bring_up_to_date(cx);
                if reports {
                    report(window);
                }
            },
        ));
        if own_window {
            self.theme_subscription =
                Some(cx.observe_global::<crate::app_theme::Mode>(|root, cx| root.tell_mode(cx)));
        }
    }

    /// A new process is told with the rest (`tell_new_process`).
    fn tell_mode(&mut self, cx: &gpui::App) {
        let dark = crate::app_theme::is_dark(cx);
        if self.told != Some(self.window_state.owner()) || self.told_dark == Some(dark) {
            return;
        }
        self.told_dark = Some(dark);
        let window_id = self.window_id;
        let _ = push_event(
            &self.runtime,
            NativeEvent::WindowAppearance { dark, window_id },
        );
    }

    pub(crate) fn editable_input_focused(&self, window: &gpui::Window, cx: &gpui::App) -> bool {
        let primitive_input_focused = text_input_focused(&self.input_entities, window, cx);

        #[cfg(feature = "components")]
        let component_input_focused = self.components.editable_input_focused(window, cx);
        #[cfg(not(feature = "components"))]
        let component_input_focused = false;

        primitive_input_focused || component_input_focused
    }

    /// Tab and Shift+Tab move keyboard focus through the window's tab stops. A focused
    /// element takes them through gpui-component's `Root` bindings; with nothing focused
    /// (a new window, or after a mouse click let go of a button) the keystroke reaches no
    /// binding, so the first (or last) tab stop takes the focus here.
    ///
    /// Esc that nothing in the window handled (no tooltip hid, no control's key handler or
    /// binding took it, no window shortcut ran for it) lets go of the keyboard focus, so
    /// the window's own plain-key shortcuts (Space, Enter) reach it again, unless the
    /// window's `release_focus` is off.
    fn observe_tab_traversal(&mut self, window: &gpui::Window, cx: &mut gpui::Context<Self>) {
        if !self.observe_commands || self.tab_subscription.is_some() {
            return;
        }

        let expected_window = window.window_handle();
        let window_state = self.window_state.clone();
        self.tab_subscription = Some(cx.observe_keystrokes(move |_root, event, window, cx| {
            let keystroke = &event.keystroke;
            let modifiers = &keystroke.modifiers;
            if window.window_handle() != expected_window {
                return;
            }
            if window_state.release_focus
                && keystroke.key == "escape"
                && !modifiers.modified()
                && event.action.is_none()
                && window.focused(cx).is_some()
                && !window_state
                    .commands()
                    .iter()
                    .any(|command| command.matches(keystroke))
            {
                window.blur(cx);
                return;
            }
            if keystroke.key != "tab"
                || modifiers.control
                || modifiers.alt
                || modifiers.platform
                || event.action.is_some()
                || window.focused(cx).is_some()
            {
                return;
            }
            if modifiers.shift {
                window.focus_prev(cx);
            } else {
                window.focus_next(cx);
            }
        }));
    }

    /// Before anything else sees a key. While the question about a window that doesn't answer is
    /// there (`crate::unanswered`), all keys are for it. Then Esc with a `title` tooltip showing
    /// in the window only hides it (the WAI-ARIA tooltip pattern), so the focused control, the
    /// window's shortcuts and focus release see the next Esc. Then window commands with
    /// `priority: :window` run: a focused button, link or radio doesn't take Space / Enter
    /// from them. They still leave a focused text field its typing (and its editing
    /// chords), and keys to an open dialog.
    fn observe_priority_commands(&mut self, window: &gpui::Window, cx: &mut gpui::Context<Self>) {
        if !self.observe_commands || self.priority_subscription.is_some() {
            return;
        }

        let window_state = self.window_state.clone();
        let expected_window = window.window_handle();
        let root = cx.weak_entity();
        let runtime = self.runtime.clone();
        let window_id = self.window_id;
        self.priority_subscription = Some(cx.intercept_keystrokes(move |event, window, cx| {
            if window.window_handle() != expected_window {
                return;
            }
            let for_question = root.upgrade().is_some_and(|root| {
                root.update(cx, |root, cx| root.question_key(event, window, cx))
            });
            if for_question {
                cx.stop_propagation();
                return;
            }
            if event.keystroke.key == "escape"
                && !event.keystroke.modifiers.modified()
                && runtime.tooltips.dismiss_window(window_id)
            {
                window.refresh();
                cx.stop_propagation();
                return;
            }
            #[cfg(feature = "components")]
            {
                let bar = root
                    .upgrade()
                    .and_then(|root| root.read(cx).menu_bar.clone());
                if Self::opens_menu(bar.as_ref(), &event.keystroke, window, cx) {
                    cx.stop_propagation();
                    return;
                }
            }
            let commands = window_state.commands();
            let Some(command) = commands
                .iter()
                .find(|command| command.window_priority && command.matches(&event.keystroke))
            else {
                return;
            };
            let editing = root
                .upgrade()
                .is_some_and(|root| root.read(cx).editable_input_focused(window, cx));
            let typed = if command.plain_key {
                !function_key(&event.keystroke)
                    && (editing || in_context(event, crate::element::TEXT_SURFACE_CONTEXT))
            } else {
                editing && field_keeps(event, window, cx)
            };
            if typed || dialog_open(window, cx) {
                return;
            }
            // Held down with `repeat: false`: the key is still the command's (the focused
            // control doesn't get it), but it runs once per press.
            if !event.is_held || command.repeat {
                let _ = push_event(
                    &runtime,
                    NativeEvent::Command {
                        window_id,
                        event: command.id.clone(),
                        repeat: event.is_held,
                    },
                );
            }
            cx.stop_propagation();
        }));
    }

    /// The menus of the newest frame.
    #[cfg(feature = "components")]
    pub(crate) fn menus(&self) -> Arc<Vec<crate::menus::Menu>> {
        self.window_state.menus()
    }

    fn menu_owner(&self, cx: &gpui::Context<Self>) -> crate::menus::Owner {
        crate::menus::Owner {
            root: cx.weak_entity(),
            runtime: self.runtime.clone(),
            window_id: self.window_id,
        }
    }

    /// Shows the menus of the frame that is drawn, if they are others than before.
    fn show_menus(&mut self, window: &gpui::Window, cx: &mut gpui::Context<Self>) {
        let menus = self.window_state.menus();
        if Arc::ptr_eq(&menus, &self.shown_menus) {
            return;
        }
        if cfg!(target_os = "macos") {
            if window.is_window_active() {
                crate::menus::show_in_system(&menus, cx);
            }
        } else {
            #[cfg(feature = "components")]
            let owner = self.menu_owner(cx);
            #[cfg(feature = "components")]
            crate::menus::show_in_window(&mut self.menu_bar, &menus, &owner, cx);
            #[cfg(not(feature = "components"))]
            if !menus.is_empty() {
                static SAID: std::sync::Once = std::sync::Once::new();
                SAID.call_once(|| {
                    eprintln!(
                        "hob: this build has no component library, so no menu bar is drawn; the \
                         shortcuts of its items work"
                    );
                });
            }
        }
        self.shown_menus = menus;
    }

    /// Alt with a letter opens the menu of the window's bar that has it, and the letter alone does
    /// while the bar has the keyboard. Whether the key was for that.
    #[cfg(feature = "components")]
    fn opens_menu(
        bar: Option<&gpui::Entity<gpui_component::menu::AppMenuBar>>,
        keystroke: &gpui::Keystroke,
        window: &mut gpui::Window,
        cx: &mut gpui::App,
    ) -> bool {
        let Some(bar) = bar else {
            return false;
        };
        let held = keystroke.modifiers;
        let other = held.control || held.platform || held.function || held.shift;
        let asked = !other && (held.alt || bar.read(cx).is_on_titles(window));
        asked
            && !dialog_open(window, cx)
            && bar.update(cx, |bar, cx| bar.open_by_letter(&keystroke.key, window, cx))
    }

    fn observe_commands(&mut self, window: &gpui::Window, cx: &mut gpui::Context<Self>) {
        let no_menus = self.window_state.menus().is_empty();
        if !self.observe_commands
            || self.command_subscription.is_some()
            || (self.window_state.commands().is_empty() && no_menus)
        {
            return;
        }

        let expected_window = window.window_handle();
        let window_state = self.window_state.clone();
        let runtime = self.runtime.clone();
        let window_id = self.window_id;
        self.command_subscription = Some(cx.observe_keystrokes(move |root, event, window, cx| {
            if window.window_handle() != expected_window {
                return;
            }

            // A menu shortcut already reported its command through MenuCommand. A shortcut
            // whose menus are gone stays in the keymap but reports nothing; the window's
            // own command for the chord still runs.
            if event
                .action
                .as_ref()
                .and_then(|action| action.as_any().downcast_ref::<MenuCommand>())
                .is_some_and(|command| menu_command_installed(cx, &command.id))
            {
                return;
            }
            // The menu bar of macOS has seen to it.
            let action = event.action.as_ref();
            if action.is_some_and(|action| action.as_any().is::<crate::menus::ChosenInMenu>()) {
                return;
            }
            let editing = root.editable_input_focused(window, cx);
            match asked_for(&window_state, event, editing, window, cx) {
                Some(AskedFor::Item(item)) if !event.is_held => {
                    let owner = root.menu_owner(cx);
                    crate::menus::choose_by_key(&item, owner, window, cx);
                }
                Some(AskedFor::Command(command)) if !event.is_held || command.repeat => {
                    let _ = push_event(
                        &runtime,
                        NativeEvent::Command {
                            window_id,
                            event: command.id.clone(),
                            repeat: event.is_held,
                        },
                    );
                }
                _ => {}
            }
        }));
    }

    /// Whether the app has asked for a key that is on its way to what has the focus (`asked_for`). `root`:
    /// in which that is.
    pub(crate) fn asks_for(
        mut root: gpui::Entity<Self>,
        event: &gpui::KeyDownEvent,
        window: &mut gpui::Window,
        cx: &mut gpui::App,
    ) -> bool {
        // What is in a dialog has a root of its own. The shortcuts are the window's.
        while let Some(around) = root
            .read(cx)
            .around
            .as_ref()
            .and_then(|root| root.upgrade())
        {
            root = around;
        }
        let event = gpui::KeystrokeEvent {
            keystroke: event.keystroke.clone(),
            input_preference: if event.prefer_character_input {
                gpui::InputPreference::CharacterInput
            } else {
                gpui::InputPreference::KeyBindings
            },
            // An action that took the key would have kept it from who asks.
            action: None,
            context_stack: window.context_stack(),
            is_held: event.is_held,
        };
        let window_state = root.read(cx).window_state.clone();
        let editing = root.read(cx).editable_input_focused(window, cx);
        asked_for(&window_state, &event, editing, window, cx).is_some()
    }
}

/// What an app has asked for with a key: a menu item that hob or the system carries out, or a command.
#[cfg(feature = "real-gpui")]
enum AskedFor {
    Item(crate::menus::Item),
    Command(CommandBinding),
}

/// What of the app's the key is for, if the control with the focus doesn't keep it. `editing`: that is a
/// text field.
#[cfg(feature = "real-gpui")]
fn asked_for(
    window_state: &WindowState,
    event: &gpui::KeystrokeEvent,
    editing: bool,
    window: &mut gpui::Window,
    cx: &mut gpui::App,
) -> Option<AskedFor> {
    if let Some(item) = crate::menus::by_key(&window_state.menus(), &event.keystroke) {
        let field_did_it = editing && field_keeps(event, window, cx);
        return (!field_did_it).then_some(AskedFor::Item(item));
    }

    let commands = window_state.commands();
    let command = commands
        .iter()
        .find(|command| command.matches(&event.keystroke))?;

    // Plain keys belong to whatever control handled them first: a focused
    // editor types them and a focused menu or list binds them to actions.
    // Enter and Space activate a focused button (it handles them on key down,
    // which leaves no action behind). Escape leaves a text field's task, so it
    // isn't the editor's to keep. Nor is a function key: it types nothing.
    let key = event.keystroke.key.as_str();
    let reserved = if command.plain_key && key == "escape" {
        event.action.is_some()
    } else if command.plain_key {
        event.action.is_some()
            // A letter in an open menu chooses an item, or nothing.
            || in_context(event, "PopupMenu")
            || in_context(event, "AppMenuBar")
            || (!function_key(&event.keystroke)
                && (editing || in_context(event, crate::element::TEXT_SURFACE_CONTEXT)))
            // Enter answers an open dialog, or nothing, never the page behind it.
            || (key == "enter" && dialog_open(window, cx))
            || (matches!(key, "enter" | "space")
                // Where the key went: opening a select moves the focus.
                && in_context(event, crate::element::ACTIVATABLE_CONTEXT))
    } else {
        editing && field_keeps(event, window, cx)
    };
    (!reserved).then(|| AskedFor::Command(command.clone()))
}

/// F1 and the others. They neither type nor edit, so a text field has no use for them.
#[cfg(feature = "real-gpui")]
fn function_key(keystroke: &gpui::Keystroke) -> bool {
    keystroke
        .key
        .strip_prefix('f')
        .is_some_and(|number| number.parse::<u8>().is_ok())
}

/// Whether the key went to an element in the key context `context`.
#[cfg(feature = "real-gpui")]
fn in_context(event: &gpui::KeystrokeEvent, context: &str) -> bool {
    event
        .context_stack
        .iter()
        .any(|entered| entered.contains(context))
}

/// Whether one of the primitive text inputs `inputs` has the focus.
#[cfg(feature = "real-gpui")]
pub(crate) fn text_input_focused(
    inputs: &HashMap<String, gpui::Entity<NativeTextInput>>,
    window: &gpui::Window,
    cx: &gpui::App,
) -> bool {
    use gpui::Focusable;

    inputs
        .values()
        .any(|input| input.read(cx).focus_handle(cx).is_focused(window))
}

/// Whether a dialog (`UI.Overlay.dialog`) is open over the window.
#[cfg(all(feature = "real-gpui", feature = "components"))]
fn dialog_open(window: &mut gpui::Window, cx: &mut gpui::App) -> bool {
    use gpui_component::WindowExt;
    window.has_active_dialog(cx)
}

#[cfg(all(feature = "real-gpui", not(feature = "components")))]
fn dialog_open(_window: &mut gpui::Window, _cx: &mut gpui::App) -> bool {
    false
}

#[cfg(feature = "real-gpui")]
impl Drop for ElixirRoot {
    fn drop(&mut self) {
        self.retain_inputs(&HashSet::new());
        // A dialog's content root goes with the dialog: its layout is off screen.
        if self.is_dialog() {
            self.runtime
                .inspector
                .forget_layer(self.window_id, self.inspect_layer);
        } else {
            self.runtime.frame_times.forget(self.window_id);
            crate::stream::window_closed(&self.runtime, self.window_id);
        }
    }
}

#[cfg(feature = "real-gpui")]
impl gpui::Render for ElixirRoot {
    fn render(
        &mut self,
        _window: &mut gpui::Window,
        cx: &mut gpui::Context<Self>,
    ) -> impl gpui::IntoElement {
        let frame_started = std::time::Instant::now();
        self.observe_commands(_window, cx);
        self.observe_priority_commands(_window, cx);
        self.observe_tab_traversal(_window, cx);
        self.observe_window_activation(_window, cx);
        self.observe_window_appearance(_window, cx);
        self.observe_window_state(_window, cx);
        scale_rem_size(self.runtime.ui_scale(), _window, cx);

        let (tree, acknowledged_events, generation, tree_base) =
            self.window_state.tree(crate::app_theme::is_dark(cx));
        // A dialog's root paints inside the main root's frame.
        if !self.is_dialog() {
            if self.runtime.own_window.is_some() {
                self.runtime.events.drawn(generation);
                self.tell_new_process(_window, cx);
                self.show_menus(_window, cx);
            }
            if let Ok(mut bounds) = self.runtime.element_bounds.lock() {
                bounds.begin_frame(self.window_id);
            }
        }
        let mut active_input_ids = HashSet::new();
        #[cfg(feature = "components")]
        self.components.begin_render();
        let layer = self.inspect_layer();
        let extents =
            (self.window_state.tells_overflow && !self.is_dialog() && !self.told_overflow.get())
                .then(crate::overflow::Extents::default);
        if !self.is_dialog() {
            crate::stream::window_draw_started(&self.runtime, self.window_id, _window);
            self.picture_tiles
                .get_or_insert_with(|| crate::picture_tiles::TilesOf::new(_window))
                .draw_started();
        }
        let element = crate::inspect::in_layer(layer, generation, || {
            tree.render(&mut ElementRenderContext {
                runtime: self.runtime.clone(),
                window_id: self.window_id,
                acknowledged_events,
                next_element_id: 0,
                tree_index: tree_base,
                id_namespace: self.id_namespace.clone(),
                active_input_ids: &mut active_input_ids,
                input_entities: &mut self.input_entities,
                #[cfg(feature = "components")]
                components: &mut self.components,
                window: _window,
                cx,
                radio_group: None,
                scroll_reveal: None,
                extents: extents.clone(),
                said: None,
                #[cfg(feature = "components")]
                item_clicks: None,
            })
        });
        if let Some(extents) = extents {
            self.tell_overflow_after_frame(extents, _window);
        }
        self.retain_inputs(&active_input_ids);
        #[cfg(feature = "components")]
        self.components.finish_render(_window, cx);

        #[cfg(feature = "components")]
        let element = match &self.menu_bar {
            Some(menu_bar) => {
                use gpui::{IntoElement, ParentElement, Styled};

                gpui::div()
                    .size_full()
                    .flex()
                    .flex_col()
                    .child(gpui::div().flex_none().child(menu_bar.clone()))
                    .child(gpui::div().relative().flex_1().min_h_0().child(element))
                    .into_any_element()
            }
            None => element,
        };

        // With the component library its root does this.
        #[cfg(not(feature = "components"))]
        let element = if self.runtime.own_window.is_some() {
            use gpui::{IntoElement, ParentElement, Styled};
            use hob_core::theme::{Palette, ThemeColor};

            let palette = Palette::installed();
            gpui::div()
                .size_full()
                .bg(gpui::rgba(palette.get(ThemeColor::Background)))
                .text_color(gpui::rgba(palette.get(ThemeColor::Foreground)))
                .child(element)
                .into_any_element()
        } else {
            element
        };

        #[cfg(feature = "components")]
        if let (Some(focus), Some(key_handler)) =
            (self.dialog_focus.clone(), self.dialog_key_handler.clone())
        {
            use gpui::{
                InteractiveElement, IntoElement, ParentElement, StatefulInteractiveElement,
            };

            let element = gpui::div()
                .id("hob-dialog-content")
                // The dialog around it is gpui-base's. The focus is here, and an element without a
                // role isn't there for a screen reader. It has the title too: VoiceOver says what
                // gets the focus, and not the dialog it is in.
                .role(gpui::Role::Group)
                .aria_label(self.dialog_title.clone())
                // A Tab stop, so the dialog's focus trap holds even when it has no control
                // to Tab to; the inspector reads it as the dialog having focus.
                .track_focus(&focus.tab_stop(true))
                .on_key_down(move |event, window, cx| key_handler(event, window, cx))
                .child(element)
                .into_any_element();
            return acknowledge_frame(element, None, self, _window, frame_started, generation);
        }

        let question = self.question_element(_window, cx);
        acknowledge_frame(element, question, self, _window, frame_started, generation)
    }
}

/// Text a template gives no size (and anything measured in rems) grows with the display's
/// UI scale too: the window's rem is its usual size (gpui-component's theme font size, or
/// gpui's 16 px) times the scale.
#[cfg(feature = "real-gpui")]
fn scale_rem_size(scale: f32, window: &mut gpui::Window, cx: &gpui::App) {
    #[cfg(feature = "components")]
    let theme_size = cx
        .try_global::<gpui_component::Theme>()
        .map(|theme| theme.font_size);
    #[cfg(not(feature = "components"))]
    let theme_size = {
        let _ = cx;
        None
    };
    let size = f32::from(theme_size.unwrap_or(gpui::px(16.)) * scale);
    window.set_rem_size(gpui::px(crate::ui_scale::text_size(size)));
}

#[cfg(feature = "real-gpui")]
/// Completes `element`, the root's content drawn from its tree of `generation`: the
/// inspector's frame bracket around it, the frame barrier, focus release.
fn acknowledge_frame(
    element: gpui::AnyElement,
    question: Option<gpui::AnyElement>,
    root: &ElixirRoot,
    window: &gpui::Window,
    frame_started: std::time::Instant,
    generation: u64,
) -> gpui::AnyElement {
    use gpui::{IntoElement, ParentElement, Styled};
    use std::sync::atomic::Ordering;

    let element = crate::inspect::frame_bracket(
        element,
        root.runtime.clone(),
        root.window_id,
        root.inspect_layer(),
        generation,
    );
    let window_state = root.window_state.clone();
    let content_root = !root.is_dialog();
    let release_focus = content_root && window_state.release_focus;
    let barrier = gpui::canvas(
        move |_bounds, window, cx| {
            if content_root && !fit_decorations(window, &window_state, cx) {
                return;
            }
            // The one it draws: a window's process may have given it a newer tree meanwhile.
            let frame_generation = window_state
                .scheduled_frame_generation
                .fetch_add(1, Ordering::AcqRel)
                + 1;
            let window_state = window_state.clone();
            window.on_next_frame(move |_window, _cx| {
                complete_frame(&window_state, generation, frame_generation)
            });
        },
        move |_bounds, _prepaint, window, _cx| {
            // A click where nothing takes the focus (nothing focusable under it: each
            // focusable element takes the focus on mouse down and says so with
            // `prevent_default`) lets go of the keyboard focus. Registered before the
            // content paints, so it runs after the content's own handlers.
            if release_focus {
                window.on_mouse_event(|event: &gpui::MouseDownEvent, phase, window, cx| {
                    if phase == gpui::DispatchPhase::Bubble
                        && event.button == gpui::MouseButton::Left
                        && !window.default_prevented()
                        && window.focused(cx).is_some()
                    {
                        window.blur(cx);
                    }
                });
            }
        },
    )
    .absolute()
    .size_full();

    // A window's content root is sized in pixels: everything inside (a menu bar, the
    // content below it) sizes against it. A dialog's content root fills what its dialog
    // gives it.
    let root_div = gpui::div().relative();
    let root_div = if root.is_dialog() {
        root_div.size_full()
    } else {
        let size = content_bounds(window).size;
        root_div.w(size.width).h(size.height)
    };

    // Painted after the content: the frame's build-and-paint time (`Hob.Inspector.perf`),
    // for a window's content root (a dialog's content is part of its window's frame).
    let timer = content_root.then(|| {
        let runtime = root.runtime.clone();
        let window_id = root.window_id;
        gpui::canvas(
            |_bounds, _window, _cx| {},
            move |_bounds, _prepaint, _window, _cx| {
                runtime
                    .frame_times
                    .record(window_id, frame_started.elapsed())
            },
        )
        .absolute()
        .size_0()
    });

    // The window's latest one-off announcement, outside the app's tree.
    let announcement = content_root
        .then(|| root.runtime.announcements.nodes(root.window_id))
        .flatten();

    root_div
        .child(barrier)
        .child(element)
        .children(timer)
        .children(announcement)
        .children(question)
        .into_any_element()
}

/// Where a window's content (its root view) is in the window, in points: all of it, but
/// for the client-side decorations gpui-component's `Root` draws around the content when
/// the window system leaves them to the app (Wayland without server decorations): a
/// shadow (the window's client inset) and a frame inside it, on each side not tiled.
/// The inspector's positions, input and captures are the content's.
#[cfg(feature = "real-gpui")]
pub(crate) fn content_bounds(window: &gpui::Window) -> gpui::Bounds<gpui::Pixels> {
    let viewport = window.viewport_size();
    let insets = decoration_insets(window);
    gpui::Bounds {
        origin: gpui::point(insets.left, insets.top),
        size: gpui::size(
            viewport.width - insets.left - insets.right,
            viewport.height - insets.top - insets.bottom,
        ),
    }
}

/// `window_border`'s frame inside its shadow (gpui-component's `BORDER_SIZE`).
#[cfg(feature = "components")]
const DECORATION_FRAME: gpui::Pixels = gpui::px(1.0);

#[cfg(feature = "components")]
fn decoration_insets(window: &gpui::Window) -> gpui::Edges<gpui::Pixels> {
    let gpui::Decorations::Client { tiling } = window.window_decorations() else {
        return gpui::Edges::default();
    };
    // The shadow on each side not tiled; it counts the client inset before the first
    // frame sets it, so this holds for the frame being laid out too.
    let shadow = gpui_component::window_paddings(window);
    let side = |tiled: bool, shadow: gpui::Pixels| {
        if tiled {
            gpui::px(0.0)
        } else {
            shadow + DECORATION_FRAME
        }
    };
    gpui::Edges {
        top: side(tiling.top, shadow.top),
        right: side(tiling.right, shadow.right),
        bottom: side(tiling.bottom, shadow.bottom),
        left: side(tiling.left, shadow.left),
    }
}

/// Without gpui-component the app draws no decorations: the content is the window.
#[cfg(all(feature = "real-gpui", not(feature = "components")))]
fn decoration_insets(_window: &gpui::Window) -> gpui::Edges<gpui::Pixels> {
    gpui::Edges::default()
}

/// The window size that gives `window` content of `size`: `size` plus its decorations.
#[cfg(feature = "real-gpui")]
fn window_size_for_content(
    window: &gpui::Window,
    size: gpui::Size<gpui::Pixels>,
) -> gpui::Size<gpui::Pixels> {
    size + window.viewport_size() - content_bounds(window).size
}

/// How long frames wait for a resize to fit decorations before going on at whatever size
/// the window system gave (one that refuses or clamps the size never confirms it).
#[cfg(feature = "real-gpui")]
const FIT_TIMEOUT: std::time::Duration = std::time::Duration::from_millis(500);

/// Keeps a floating window's content the size it was given (when opened, the requested
/// size) when the app starts or stops drawing decorations around it: on Wayland the
/// compositor settles them only after the window exists, after its first frame. False
/// while the window is the wrong size: a resize for them is still landing (on Wayland on
/// the next turn of the event loop, on X11 when the server's configure notify arrives).
#[cfg(feature = "real-gpui")]
fn fit_decorations(
    window: &mut gpui::Window,
    window_state: &SharedWindow,
    cx: &mut gpui::App,
) -> bool {
    let Ok(mut target) = window_state.fit_target.lock() else {
        return true;
    };
    match *target {
        Some(size) if !same_size(window.viewport_size(), size) => return false,
        Some(_) => *target = None,
        None => {}
    }
    drop(target);

    // A maximized, fullscreen or tiled window's size is the window system's.
    let tiled = matches!(
        window.window_decorations(),
        gpui::Decorations::Client { tiling } if tiling.is_tiled()
    );
    let floating = !(tiled || window.is_maximized() || window.is_fullscreen());
    let Ok(mut sized_for) = window_state.decorations.lock() else {
        return true;
    };
    let fit = decoration_fit(
        floating,
        window.viewport_size(),
        *sized_for,
        decoration_insets(window),
    );
    *sized_for = fit.sized_for;
    drop(sized_for);
    let Some(size) = fit.resize else {
        return true;
    };

    window.resize(size);
    *window_state
        .fit_target
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(size);
    let fit_target = window_state.fit_target.clone();
    let executor = cx.background_executor().clone();
    window
        .spawn(cx, async move |cx| {
            executor.timer(FIT_TIMEOUT).await;
            let mut target = fit_target
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            if *target == Some(size) {
                *target = None;
                drop(target);
                cx.update(|window, _cx| window.refresh()).ok();
            }
        })
        .detach();
    false
}

/// Window sizes equal but for rounding to device pixels.
#[cfg(feature = "real-gpui")]
fn same_size(a: gpui::Size<gpui::Pixels>, b: gpui::Size<gpui::Pixels>) -> bool {
    (a.width - b.width).abs() < gpui::px(1.0) && (a.height - b.height).abs() < gpui::px(1.0)
}

/// What a frame does about the decorations around the content: the decorations the
/// window is now sized for, and the size to resize it to, if any.
#[cfg(feature = "real-gpui")]
#[derive(Debug, PartialEq)]
struct DecorationFit {
    sized_for: gpui::Edges<gpui::Pixels>,
    resize: Option<gpui::Size<gpui::Pixels>>,
}

/// A floating window whose decorations changed from `sized_for` to `insets` grows (or
/// shrinks) by the difference, so its content keeps its size. A tiled, maximized or
/// fullscreen window is sized by the window system and its tiled sides have no
/// decorations: it neither resizes nor changes what it is sized for, so going back to
/// floating (where the window system restores the floating size) changes nothing either.
#[cfg(feature = "real-gpui")]
fn decoration_fit(
    floating: bool,
    viewport: gpui::Size<gpui::Pixels>,
    sized_for: gpui::Edges<gpui::Pixels>,
    insets: gpui::Edges<gpui::Pixels>,
) -> DecorationFit {
    if !floating || sized_for == insets {
        return DecorationFit {
            sized_for,
            resize: None,
        };
    }
    let resize = gpui::size(
        viewport.width + insets.left - sized_for.left + insets.right - sized_for.right,
        viewport.height + insets.top - sized_for.top + insets.bottom - sized_for.bottom,
    );
    DecorationFit {
        sized_for: insets,
        resize: Some(resize),
    }
}

#[cfg(feature = "real-gpui")]
fn complete_frame(window_state: &SharedWindow, generation: u64, frame_generation: u64) {
    use std::sync::atomic::Ordering;

    window_state
        .rendered_generation
        .fetch_max(generation, Ordering::AcqRel);
    window_state
        .completed_frame_generation
        .fetch_max(frame_generation, Ordering::AcqRel);

    complete_waiters(&window_state.frame_waiters, generation);
    complete_waiters(&window_state.next_frame_waiters, frame_generation);
}

#[cfg(feature = "real-gpui")]
fn complete_waiters(waiters: &Mutex<Vec<(u64, WindowCommandReply)>>, generation: u64) {
    if let Ok(mut waiters) = waiters.lock() {
        let mut pending = Vec::new();
        for (target, reply) in std::mem::take(&mut *waiters) {
            if target <= generation {
                send_reply(reply, Ok(()));
            } else {
                pending.push((target, reply));
            }
        }
        *waiters = pending;
    }
}

#[cfg(feature = "real-gpui")]
fn await_generation(
    completed: &std::sync::atomic::AtomicU64,
    waiters: &Mutex<Vec<(u64, WindowCommandReply)>>,
    target: u64,
    reply: WindowCommandReply,
) {
    use std::sync::atomic::Ordering;

    if completed.load(Ordering::Acquire) >= target {
        send_reply(reply, Ok(()));
        return;
    }

    match waiters.lock() {
        Ok(mut waiters) => {
            if completed.load(Ordering::Acquire) >= target {
                send_reply(reply, Ok(()));
            } else {
                waiters.push((target, reply));
            }
        }
        Err(_error) => send_reply(reply, Err("runtime_lock_failed".to_string())),
    }
}

#[cfg(feature = "real-gpui")]
pub(crate) enum WindowCommand {
    Open {
        runtime_id: u64,
        title: String,
        window_id: u64,
        width: f32,
        height: f32,
        min_size: Option<(f32, f32)>,
        resizable: bool,
        content_chrome: bool,
        close_request: bool,
        focus: bool,
        blur: bool,
        appearance: bool,
        state_changes: bool,
        window_state: SharedWindow,
        runtime: SharedRuntime,
        reply: WindowCommandReply,
    },
    Update {
        runtime_id: u64,
        window_id: u64,
        tree: Box<Tree>,
        acknowledged_events: u64,
        /// Answered with the tree's generation.
        reply: WindowGenerationReply,
    },
    /// Draws a window whose process gave it a new tree (`crate::window_process`).
    Redraw {
        runtime_id: u64,
        window_id: u64,
    },
    /// Gives the element `id` the focus once the window's newest tree is drawn.
    FocusElement {
        runtime_id: u64,
        window_id: u64,
        id: String,
    },
    /// Has the system open something for a window that has a process (`crate::external`).
    OpenExternal {
        runtime_id: u64,
        window_id: u64,
        asker: rustler::LocalPid,
        asked: crate::external::Asked,
    },
    /// Shows a dialog for files for a window that has a process (`crate::file_dialogs`).
    AskForPaths {
        runtime_id: u64,
        window_id: u64,
        asker: rustler::LocalPid,
        asked: crate::file_dialogs::Asked,
    },
    /// Which displays there are, for a window that is about to open.
    Displays {
        reply: std::sync::mpsc::SyncSender<Vec<crate::window_place::Display>>,
    },
    /// A window that has a process got or lost the focus, or closed. `since`: it was looked at
    /// a moment ago, after that move, when none had it.
    FocusMoved {
        since: Option<u64>,
    },
    Close {
        runtime_id: u64,
        window_id: u64,
        reply: WindowCommandReply,
    },
    AwaitFrame {
        runtime_id: u64,
        window_id: u64,
        /// How long the frame is waited for.
        timeout: std::time::Duration,
        reply: WindowCommandReply,
    },
    FrameToken {
        runtime_id: u64,
        window_id: u64,
        reply: WindowGenerationReply,
    },
    AwaitFrameAfter {
        runtime_id: u64,
        window_id: u64,
        generation: u64,
        /// How long the frame is waited for.
        timeout: std::time::Duration,
        reply: WindowCommandReply,
    },
    ShutdownRuntime {
        runtime_id: u64,
        reply: Option<WindowCommandReply>,
    },
    /// The VM is halting (`crate::runtime::shutdown_gpui`): closes every window and ends the
    /// application loop. Commands sent after it fail with `hob_runtime_stopped`.
    Quit,
    SetAppIdentity {
        identifier: String,
        name: String,
        reply: WindowCommandReply,
    },
    /// Makes a decoded icon the application's (`crate::app_icon`).
    SetAppIcon {
        icon: Box<crate::app_icon::AppIcon>,
        reply: WindowCommandReply,
    },
    SetTheme {
        dark: bool,
        given: crate::app_theme::Given,
        reply: WindowCommandReply,
    },
    /// Somebody wants another theme (`crate::app_theme::want`).
    FollowTheme {
        reply: WindowCommandReply,
    },
    SetFonts {
        fonts: Vec<Vec<u8>>,
        family: Option<String>,
        reply: WindowCommandReply,
    },
    PlatformClosed {
        platform_id: gpui::WindowId,
    },
    /// Brings a window and the app to the front (`activate_window`, `focus`), or asks for
    /// the user's attention without taking focus (`request_window_attention`).
    Activate {
        runtime_id: u64,
        window_id: u64,
        focus: bool,
        reply: WindowCommandReply,
    },
    /// Has screen readers announce `text` once (`announce`, `Hob.Runtime.announce/4`).
    Announce {
        runtime_id: u64,
        window_id: u64,
        text: String,
        assertive: bool,
        reply: WindowCommandReply,
    },
    /// Asks whether to close a window that doesn't answer, or no longer (`crate::unanswered`).
    Question {
        runtime_id: u64,
        window_id: u64,
        texts: Option<crate::unanswered::Texts>,
    },
    /// Shows the system open or save dialog for a window (`prompt_path`); the chosen paths
    /// come back later as a `:change` event named `event` (a list of paths, nil if cancelled).
    PromptPath {
        runtime_id: u64,
        window_id: u64,
        request: PathRequest,
        reply: WindowCommandReply,
    },
    /// Hands a URL or path to the system (`system_open`): `kind` is `url` (its handler
    /// opens it), `path` (its default application opens it) or `reveal` (the file manager
    /// shows it). Headless, the platform hands nothing over.
    SystemOpen {
        kind: String,
        target: String,
        reply: WindowCommandReply,
    },
    /// Installs the application menus (`set_menus` lines) for runtime `runtime_id`: they
    /// stay until menus are set again or that runtime shuts down. No lines remove them.
    SetMenus {
        runtime_id: u64,
        lines: Vec<String>,
        reply: WindowCommandReply,
    },
    /// A menu item was chosen: report its command to the active window.
    MenuAction {
        id: String,
    },
    /// An item of the menu bar of macOS was chosen, for the window that has the focus.
    ChosenInMenu(crate::menus::ChosenInMenu),
    /// Frees the GPU texture of an image that is no longer installed as a resource.
    DropImage {
        image: std::sync::Arc<gpui::RenderImage>,
    },
    /// Dispatches pointer, key or text input into a window as the platform would
    /// (`Hob.Inspector`), whether or not the window has focus.
    Inject {
        runtime_id: u64,
        window_id: u64,
        inputs: Vec<crate::inspect::InjectedAction>,
        reply: WindowCommandReply,
    },
    /// Reports a window's place on screen (`Hob.Inspector`).
    Describe {
        runtime_id: u64,
        window_id: u64,
        reply: std::sync::mpsc::SyncSender<Result<crate::inspect::WindowInfo, String>>,
    },
    /// A window's native handle and whether its last frame was drawn with accessibility on
    /// (`crate::os_accessibility`); with `redraw`, it is asked to draw again first.
    #[cfg(not(target_os = "macos"))]
    OsAccessibilityTarget {
        runtime_id: u64,
        window_id: u64,
        redraw: bool,
        reply: std::sync::mpsc::SyncSender<Result<crate::os_accessibility::Target, String>>,
    },
    /// Reads a window's NSAccessibility tree, or turns accessibility on and asks for a
    /// frame first (`src/os_accessibility_macos.rs`): `ready_after` is the frame generation
    /// the tree is the window's from once it was turned on.
    #[cfg(target_os = "macos")]
    OsAccessibilityStep {
        runtime_id: u64,
        window_id: u64,
        ready_after: Option<u64>,
        reply: std::sync::mpsc::SyncSender<Result<crate::os_accessibility::Step, String>>,
    },
    /// Renders a window's last frame offscreen and reads its pixels (`Hob.Inspector`).
    Capture {
        runtime_id: u64,
        window_id: u64,
        reply: std::sync::mpsc::SyncSender<Result<crate::inspect::CapturedFrame, String>>,
    },
    /// Pauses, steps, finishes or resumes the animation clock and redraws every window
    /// (`Hob.Inspector.clock`).
    /// Replies with the clock's state and, unless only asked for it, a receiver per window
    /// of runtime `runtime_id` that completes with the first frame drawn after the change.
    Clock {
        runtime_id: u64,
        request: crate::clock::ClockRequest,
        reply: std::sync::mpsc::SyncSender<Result<crate::clock::ClockChange, String>>,
    },
    /// Fits runtime `runtime_id`'s windows to their minimum size at the display's new UI
    /// scale (`crate::ui_scale::fit_minimum_size`).
    UiScale {
        runtime_id: u64,
        reply: WindowCommandReply,
    },
    /// Changes or reads the app's appearance or clipboard (`crate::environment`).
    Environment(crate::environment::Work),
    /// A streamed image's windows draw again (`crate::stream`).
    StreamRedraw(crate::stream::Redraw),
}

#[cfg(all(feature = "real-gpui", feature = "components"))]
type NativeWindowRoot = gpui_component::Root;

#[cfg(all(feature = "real-gpui", not(feature = "components")))]
type NativeWindowRoot = ElixirRoot;

#[cfg(feature = "real-gpui")]
struct ManagedWindow {
    handle: gpui::WindowHandle<NativeWindowRoot>,
    view: gpui::Entity<ElixirRoot>,
    state: SharedWindow,
    runtime: SharedRuntime,
    /// The minimum size the template gave, in template points.
    min_size: Option<(f32, f32)>,
    /// What the window leaves free of the work area, opening and growing alike.
    allowance: Allowance,
    /// How the UI scale last made the window larger, and its placement still to be made.
    scaling: crate::ui_scale::Scaling,
    /// The title it opened with: the name of its window in the platform's accessibility
    /// tree (`crate::os_accessibility`). macOS reads the window's own tree instead.
    #[cfg(not(target_os = "macos"))]
    title: String,
}

#[cfg(feature = "real-gpui")]
impl ManagedWindow {
    /// Whether the window has a process of its own (`crate::window_process`). The menus and
    /// commands of `Hob.Runtime` aren't for it.
    fn has_process(&self) -> bool {
        self.runtime.own_window.is_some()
    }
}

#[cfg(feature = "real-gpui")]
type WindowKey = (u64, u64);

/// Registers application fonts and, with `family`, makes it every window's default.
#[cfg(feature = "real-gpui")]
fn set_application_fonts(
    fonts: Vec<Vec<u8>>,
    family: Option<String>,
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let fonts = fonts.into_iter().map(std::borrow::Cow::Owned).collect();
    cx.text_system()
        .add_fonts(fonts)
        .map_err(|error| error.to_string())?;

    #[cfg(feature = "components")]
    if let Some(family) = family {
        gpui_component::Theme::global_mut(cx).font_family = family.into();
    }
    #[cfg(not(feature = "components"))]
    let _ = family;

    windows.values().try_for_each(|window| {
        window
            .handle
            .update(cx, |_root, native_window, _cx| native_window.refresh())
            .map_err(|error| error.to_string())
    })
}

/// The operating system's platform. On Linux, one that opens windows wherever a display
/// server is named: `gpui_platform::current_platform` opens none as soon as GPUI_HEADLESS
/// is set, whatever it says. It connects when the application runs, and calls itself
/// headless until then.
#[cfg(feature = "real-gpui")]
fn native_platform() -> std::rc::Rc<dyn gpui::Platform> {
    #[cfg(target_os = "linux")]
    let platform = gpui_platform_linux::linux_platform(gpui::WindowingModes::all());
    #[cfg(not(target_os = "linux"))]
    let platform = gpui_platform::current_platform(false);
    platform
}

#[cfg(feature = "real-gpui")]
pub(crate) fn run_gpui(
    mut commands: mpsc::UnboundedReceiver<WindowCommand>,
    command_tx: mpsc::UnboundedSender<WindowCommand>,
    ready: std::sync::mpsc::SyncSender<Result<(), &'static str>>,
) {
    use gpui::App;

    #[cfg(target_os = "macos")]
    if !crate::app_nap::allowed() {
        crate::app_nap::prevent();
    }

    #[cfg(target_os = "windows")]
    crate::dpi::declare_awareness();

    let platform = native_platform();
    let platform = if crate::headless::enabled() {
        crate::headless::platform(platform)
    } else {
        platform
    };
    let application =
        gpui::Application::with_platform(platform).with_quit_mode(gpui::QuitMode::Explicit);

    #[cfg(feature = "components")]
    let application = application.with_assets(gpui_kit_assets::Assets);

    application.on_reopen(|_cx| crate::quitting::reopen());
    application.run(move |cx: &mut App| {
        crate::inspect::platform_started(cx.compositor_name());
        #[cfg(target_os = "macos")]
        crate::quitting::system::listen();
        #[cfg(feature = "components")]
        gpui_component::init(cx);
        // The inspector sees drawn context menus; headless windows only ever get those
        // (no person can dismiss an OS menu there; HOB_INSPECT turns them on too).
        #[cfg(feature = "components")]
        gpui_component::menu::observe_menus(crate::inspect::menu_observer);
        if crate::headless::enabled() {
            crate::inspect::draw_menus();
        }

        bind_input_keys(cx);
        crate::record::install();

        let menu_tx = command_tx.clone();
        cx.on_action(move |action: &MenuCommand, _cx| {
            let _ = menu_tx.unbounded_send(WindowCommand::MenuAction {
                id: action.id.clone(),
            });
        });

        let chosen_tx = command_tx.clone();
        cx.on_action(move |chosen: &crate::menus::ChosenInMenu, cx| {
            if !crate::menus::choosable_in_system(chosen, cx) {
                cx.propagate();
                return;
            }
            let _ = chosen_tx.unbounded_send(WindowCommand::ChosenInMenu(chosen.clone()));
        });

        let window_closed_subscription = cx.on_window_closed(move |_cx, platform_id| {
            let _ = command_tx.unbounded_send(WindowCommand::PlatformClosed { platform_id });
        });

        cx.spawn(async move |cx| {
            let _window_closed_subscription = window_closed_subscription;
            let mut windows = HashMap::<WindowKey, ManagedWindow>::new();
            let mut identity: Option<(String, String)> = None;
            let app_icon = crate::app_icon::SharedIcon::default();

            let mut first = true;
            while let Some(command) = commands.next().await {
                if matches!(command, WindowCommand::Open { .. }) && std::mem::take(&mut first) {
                    desktop_appearance(cx).await;
                }
                let quit = matches!(command, WindowCommand::Quit);
                let opening = cx.update(|cx| {
                    handle_window_command(command, &mut windows, &mut identity, &app_icon, cx)
                });
                // GPUI opens a window on a later turn of the main loop; the commands after
                // this one may be for it, and wait.
                if let Some((task, opening)) = opening {
                    let opened = task.await;
                    cx.update(|cx| opening.finish(opened, &mut windows, &app_icon, cx));
                }
                if quit {
                    // Dropping the receiver closes the channel: later commands are refused.
                    break;
                }
            }
        })
        .detach();

        cx.activate(true);
        let _ = ready.send(Ok(()));
    });
}

/// Waits until the desktop has said whether it is dark, so the first window doesn't open light and
/// then turn dark. Not for long: a portal can be slow to start, or stuck.
#[cfg(all(feature = "real-gpui", target_os = "linux"))]
async fn desktop_appearance(cx: &gpui::AsyncApp) {
    const LONGEST: std::time::Duration = std::time::Duration::from_millis(200);
    let started = std::time::Instant::now();
    while gpui_platform_linux::appearance_pending() && started.elapsed() < LONGEST {
        let pause = std::time::Duration::from_millis(2);
        cx.background_executor().timer(pause).await;
    }
}

/// macOS and Windows say at once.
#[cfg(all(feature = "real-gpui", not(target_os = "linux")))]
async fn desktop_appearance(_cx: &gpui::AsyncApp) {}

#[cfg(feature = "real-gpui")]
type OpenTask = gpui::Task<gpui::Result<gpui::WindowHandle<NativeWindowRoot>>>;

/// A window GPUI is opening: what is kept of it once it is open, and who waits for it.
#[cfg(feature = "real-gpui")]
struct OpeningWindow {
    key: WindowKey,
    #[cfg(not(target_os = "macos"))]
    title: String,
    view: gpui::Entity<ElixirRoot>,
    state: SharedWindow,
    runtime: SharedRuntime,
    min_size: Option<(f32, f32)>,
    allowance: Allowance,
    reply: WindowCommandReply,
}

#[cfg(feature = "real-gpui")]
impl OpeningWindow {
    fn finish(
        self,
        opened: gpui::Result<gpui::WindowHandle<NativeWindowRoot>>,
        windows: &mut HashMap<WindowKey, ManagedWindow>,
        app_icon: &crate::app_icon::SharedIcon,
        cx: &mut gpui::App,
    ) {
        let result = opened.map_err(|error| error.to_string()).map(|handle| {
            crate::app_icon::attach(&handle, app_icon, cx);
            if let Some(place) = &self.state.opens_at {
                let _ = handle.update(cx, |_root, window, cx| {
                    crate::window_place::put(window, cx, place)
                });
                let maximized = place.maximized;
                let view = self.view.downgrade();
                cx.spawn(async move |cx| {
                    if maximized {
                        let _ = handle.update(cx, |_root, window, cx| {
                            crate::window_place::maximize(window, cx)
                        });
                    }
                    let _ = view.update(cx, |root, _cx| root.on_its_way = false);
                })
                .detach();
            }
            if self.runtime.own_window.is_some() {
                // It may have got the focus before it could be heard of.
                focus_moved(None);
            } else {
                attach_menu_bar(&self.view, cx);
            }
            windows.insert(
                self.key,
                ManagedWindow {
                    handle,
                    view: self.view,
                    state: self.state,
                    runtime: self.runtime,
                    min_size: self.min_size,
                    allowance: self.allowance,
                    scaling: Default::default(),
                    #[cfg(not(target_os = "macos"))]
                    title: self.title,
                },
            );
        });
        send_reply(self.reply, result);
    }
}

/// Carries out `command`. A window to open is only asked for here: the caller waits for the
/// task and then has the window finished.
#[cfg(feature = "real-gpui")]
fn handle_window_command(
    command: WindowCommand,
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    identity: &mut Option<(String, String)>,
    app_icon: &crate::app_icon::SharedIcon,
    cx: &mut gpui::App,
) -> Option<(OpenTask, OpeningWindow)> {
    match command {
        WindowCommand::Open {
            runtime_id,
            title,
            window_id,
            width,
            height,
            min_size,
            resizable,
            content_chrome,
            close_request,
            focus,
            blur,
            appearance,
            state_changes,
            window_state,
            runtime,
            reply,
        } => {
            // Before its first frame, so that none is in the other mode.
            if let Err(reason) = crate::app_theme::bring_up_to_date(cx) {
                send_reply(reply, Err(reason));
                return None;
            }
            let key = (runtime_id, window_id);
            if let Some(window) = windows.remove(&key) {
                let _ = close_managed_window(window, cx);
            }

            // The template's sizes are template points, as its lengths are.
            let scale = runtime.ui_scale();
            let scaled_min = min_size.map(|(width, height)| (width * scale, height * scale));
            let (width, height) = opening_size(
                (width, height),
                scale,
                scaled_min,
                window_state.opens_at.is_some(),
            );
            // Read before the window opens: `attach` below borrows the icon again.
            let icon = app_icon
                .borrow()
                .as_ref()
                .and_then(|icon| icon.window_options_icon());
            let (task, view) = open_gpui_window(
                WindowOpenConfig {
                    title: title.clone(),
                    window_id,
                    width,
                    height,
                    min_size: scaled_min,
                    resizable,
                    content_chrome,
                    close_request,
                    focus,
                    blur,
                    appearance,
                    state_changes,
                    app_id: identity.as_ref().map(|(id, _name)| id.clone()),
                    icon,
                },
                window_state.clone(),
                runtime.clone(),
                cx,
            );
            return Some((
                task,
                OpeningWindow {
                    key,
                    #[cfg(not(target_os = "macos"))]
                    title,
                    view,
                    state: window_state,
                    runtime,
                    min_size,
                    allowance: Allowance::new(content_chrome),
                    reply,
                },
            ));
        }
        WindowCommand::Update {
            runtime_id,
            window_id,
            tree,
            acknowledged_events,
            reply,
        } => {
            let result = update_gpui_window(
                windows,
                (runtime_id, window_id),
                *tree,
                acknowledged_events,
                cx,
            );
            let _ = reply.send(result);
        }
        WindowCommand::Displays { reply } => {
            let _ = reply.try_send(crate::window_place::displays(cx));
        }
        WindowCommand::Redraw {
            runtime_id,
            window_id,
        } => {
            if let Some(window) = windows.get(&(runtime_id, window_id)) {
                // First: a tree that comes from now on asks again.
                window
                    .state
                    .redraw_asked
                    .store(false, std::sync::atomic::Ordering::Release);
                let _ = redraw_gpui_window(window, false, cx);
            }
        }
        WindowCommand::FocusElement {
            runtime_id,
            window_id,
            id,
        } => {
            if let Some(window) = windows.get(&(runtime_id, window_id)) {
                let runtime = window.runtime.clone();
                let _ = window.handle.update(cx, |_root, window, _cx| {
                    focus_once_drawn(window, runtime, window_id, id, FRAMES_FOR_FOCUS)
                });
            }
        }
        WindowCommand::OpenExternal {
            runtime_id,
            window_id,
            asker,
            asked,
        } => {
            if let Some(window) = windows.get(&(runtime_id, window_id)) {
                let runtime = window.runtime.clone();
                let parent = window.handle.into();
                crate::external::open(asked, parent, window_id, asker, runtime, cx);
            }
        }
        WindowCommand::Question {
            runtime_id,
            window_id,
            texts,
        } => {
            if let Some(window) = windows.get(&(runtime_id, window_id)) {
                let view = window.view.clone();
                let _ = window.handle.update(cx, |_root, window, cx| {
                    view.update(cx, |view, cx| view.ask_unanswered(texts, window, cx))
                });
            }
        }
        WindowCommand::AskForPaths {
            runtime_id,
            window_id,
            asker,
            asked,
        } => {
            if let Some(window) = windows.get(&(runtime_id, window_id)) {
                let runtime = window.runtime.clone();
                let parent = window.handle.into();
                crate::file_dialogs::ask_for_window(asked, parent, window_id, asker, runtime, cx);
            }
        }
        WindowCommand::FocusMoved { since } => follow_focus(windows, since, cx),
        WindowCommand::Close {
            runtime_id,
            window_id,
            reply,
        } => {
            let result = close_gpui_window(windows, (runtime_id, window_id), cx);
            send_reply(reply, result);
        }
        WindowCommand::AwaitFrame {
            runtime_id,
            window_id,
            timeout,
            reply,
        } => await_gpui_frame(windows, (runtime_id, window_id), timeout, reply, cx),
        WindowCommand::FrameToken {
            runtime_id,
            window_id,
            reply,
        } => gpui_frame_token(windows, (runtime_id, window_id), reply),
        WindowCommand::AwaitFrameAfter {
            runtime_id,
            window_id,
            generation,
            timeout,
            reply,
        } => await_gpui_frame_after(
            windows,
            (runtime_id, window_id),
            generation,
            timeout,
            reply,
            cx,
        ),
        WindowCommand::ShutdownRuntime { runtime_id, reply } => {
            let keys = windows
                .keys()
                .filter(|(owner_id, _window_id)| *owner_id == runtime_id)
                .copied()
                .collect::<Vec<_>>();

            let result = keys
                .into_iter()
                .try_for_each(|key| close_gpui_window(windows, key, cx));
            uninstall_menus_of(runtime_id, windows, cx);

            if let Some(reply) = reply {
                send_reply(reply, result);
            }
        }
        WindowCommand::Quit => {
            for (_key, window) in windows.drain() {
                let _ = close_managed_window(window, cx);
            }
            crate::host::quit(cx);
        }
        WindowCommand::SetAppIdentity {
            identifier,
            name,
            reply,
        } => {
            let requested = (identifier, name);
            let result = match identity {
                Some(existing) if existing != &requested => {
                    Err("application_identity_conflict".to_string())
                }
                Some(_existing) => Ok(()),
                None => {
                    cx.set_app_identity(&requested.0, &requested.1);
                    *identity = Some(requested);
                    Ok(())
                }
            };
            send_reply(reply, result);
        }
        WindowCommand::SetAppIcon { icon, reply } => {
            // Headless windows are never seen: they keep the platform's icon, and a
            // headless app stays out of the Dock.
            let result = if crate::headless::enabled() {
                Ok(())
            } else {
                replace_app_icon(*icon, windows, app_icon, cx)
            };
            send_reply(reply, result);
        }
        WindowCommand::SetTheme { dark, given, reply } => {
            send_reply(reply, crate::app_theme::apply(dark, &given, cx));
        }
        WindowCommand::FollowTheme { reply } => {
            send_reply(reply, crate::app_theme::bring_up_to_date(cx));
        }
        WindowCommand::SetFonts {
            fonts,
            family,
            reply,
        } => {
            let result = set_application_fonts(fonts, family, windows, cx);
            send_reply(reply, result);
        }
        WindowCommand::PlatformClosed { platform_id } => {
            handle_platform_window_closed(windows, platform_id);
        }
        WindowCommand::Activate {
            runtime_id,
            window_id,
            focus,
            reply,
        } => {
            let result = activate_gpui_window(windows, (runtime_id, window_id), focus, cx);
            send_reply(reply, result);
        }
        WindowCommand::Announce {
            runtime_id,
            window_id,
            text,
            assertive,
            reply,
        } => {
            let result = match windows.get(&(runtime_id, window_id)) {
                Some(window) => {
                    window
                        .runtime
                        .announcements
                        .announce(window_id, text, assertive);
                    window
                        .handle
                        .update(cx, |_root, native_window, _cx| native_window.refresh())
                        .map_err(|error| error.to_string())
                }
                None => Err("unknown_window".to_string()),
            };
            send_reply(reply, result);
        }
        WindowCommand::PromptPath {
            runtime_id,
            window_id,
            request,
            reply,
        } => {
            let result = prompt_path(windows, (runtime_id, window_id), request, cx);
            send_reply(reply, result);
        }
        WindowCommand::SetMenus {
            runtime_id,
            lines,
            reply,
        } => {
            let result = set_application_menus(runtime_id, &lines, windows, cx);
            send_reply(reply, result);
        }
        WindowCommand::SystemOpen {
            kind,
            target,
            reply,
        } => {
            let path = std::path::Path::new(&target);
            let result = match kind.as_str() {
                "url" => {
                    cx.open_url(&target);
                    Ok(())
                }
                "path" => {
                    cx.open_with_system(path);
                    Ok(())
                }
                "reveal" => {
                    cx.reveal_path(path);
                    Ok(())
                }
                _ => Err(format!("unknown system_open kind: {kind}")),
            };
            send_reply(reply, result);
        }
        // A shortcut left bound by menus since replaced or removed reports nothing.
        WindowCommand::MenuAction { id } if menu_command_installed(cx, &id) => {
            let active = cx.active_window();
            let mut old_path = windows.values().filter(|window| !window.has_process());
            let target = old_path
                .clone()
                .find(|window| Some(window.handle.window_id()) == active.map(|w| w.window_id()))
                .or_else(|| old_path.next());
            if let Some(window) = target {
                let window_id = window.view.read(cx).window_id;
                let _ = push_event(
                    &window.runtime,
                    NativeEvent::Command {
                        window_id,
                        event: id,
                        repeat: false,
                    },
                );
            }
        }
        WindowCommand::MenuAction { .. } => {}
        WindowCommand::ChosenInMenu(chosen) => {
            let active = cx.active_window().map(|window| window.window_id());
            let window = windows
                .values()
                .find(|window| window.has_process() && Some(window.handle.window_id()) == active);
            match window {
                Some(window) => {
                    if let Some(item) = chosen.find(&window.state.menus()) {
                        let owner = window.view.update(cx, |root, cx| root.menu_owner(cx));
                        let _ = window.handle.update(cx, |_root, window, cx| {
                            crate::menus::choose(&item, Vec::new(), &owner, window, cx)
                        });
                    }
                }
                // An app without a window can still be quit.
                None if chosen.quits() => {
                    crate::quitting::tell(crate::quitting::Quit::User);
                }
                None => {}
            }
        }
        WindowCommand::DropImage { image } => {
            cx.drop_image(image, None);
            // GPUI can present the last scene again without drawing, and that scene may
            // still use the freed texture.
            cx.refresh_windows();
        }
        WindowCommand::Inject {
            runtime_id,
            window_id,
            inputs,
            reply,
        } => {
            let result = inject_gpui_input(windows, (runtime_id, window_id), inputs, cx);
            match windows.get(&(runtime_id, window_id)) {
                Some(window) if result.is_ok() => {
                    let handle = window.handle.into();
                    crate::covered::draw_after_input(handle, &window.state, cx, || {
                        send_reply(reply, result)
                    });
                }
                _ => send_reply(reply, result),
            }
        }
        WindowCommand::Describe {
            runtime_id,
            window_id,
            reply,
        } => {
            let result = windows
                .get(&(runtime_id, window_id))
                .ok_or_else(|| "unknown_window".to_string())
                .and_then(|window| {
                    let handle: gpui::AnyWindowHandle = window.handle.into();
                    let view = window.view.clone();
                    handle
                        .update(cx, |_root, native_window, cx| {
                            // A minimize the window system reported to no GPUI callback
                            // shows here first.
                            view.update(cx, |root, cx| root.report_window_state(native_window, cx));
                            crate::inspect::window_info(
                                native_window,
                                cx,
                                identity.as_ref().map(|(id, _name)| id.as_str()),
                                app_icon,
                            )
                        })
                        .map_err(|error| error.to_string())
                });
            let _ = reply.send(result);
        }
        #[cfg(not(target_os = "macos"))]
        WindowCommand::OsAccessibilityTarget {
            runtime_id,
            window_id,
            redraw,
            reply,
        } => {
            let result = windows
                .get(&(runtime_id, window_id))
                .ok_or_else(|| "unknown_window".to_string())
                .and_then(|window| {
                    let generation = window
                        .state
                        .completed_frame_generation
                        .load(std::sync::atomic::Ordering::Acquire);
                    let handle: gpui::AnyWindowHandle = window.handle.into();
                    let target = handle
                        .update(cx, |_root, native_window, _cx| {
                            if redraw {
                                native_window.refresh();
                            }
                            crate::os_accessibility::target(
                                native_window,
                                &window.title,
                                generation,
                            )
                        })
                        .map_err(|error| error.to_string());
                    if redraw {
                        let until = std::time::Instant::now() + std::time::Duration::from_secs(1);
                        crate::covered::drive(handle, &window.state, until, cx);
                    }
                    target
                });
            let _ = reply.send(result);
        }
        #[cfg(target_os = "macos")]
        WindowCommand::OsAccessibilityStep {
            runtime_id,
            window_id,
            ready_after,
            reply,
        } => {
            let result = windows
                .get(&(runtime_id, window_id))
                .ok_or_else(|| "unknown_window".to_string())
                .and_then(|window| {
                    let generation = window
                        .state
                        .completed_frame_generation
                        .load(std::sync::atomic::Ordering::Acquire);
                    let handle: gpui::AnyWindowHandle = window.handle.into();
                    handle
                        .update(cx, |_root, native_window, _cx| {
                            crate::os_accessibility::step(native_window, generation, ready_after)
                        })
                        .map_err(|error| error.to_string())?
                });
            let _ = reply.send(result);
        }
        WindowCommand::Capture {
            runtime_id,
            window_id,
            reply,
        } => {
            let result = windows
                .get(&(runtime_id, window_id))
                .ok_or_else(|| "unknown_window".to_string())
                .and_then(|window| {
                    let handle: gpui::AnyWindowHandle = window.handle.into();
                    handle
                        .update(cx, |_root, native_window, cx| {
                            crate::picture_tiles::draw_sharp(native_window, cx);
                            crate::inspect::capture_frame(native_window)
                        })
                        .map_err(|error| error.to_string())?
                });
            let _ = reply.send(result);
        }
        WindowCommand::Clock {
            runtime_id,
            request,
            reply,
        } => {
            let status = crate::clock::apply(request, cx);
            let frames = if request == crate::clock::ClockRequest::Status {
                Vec::new()
            } else {
                let until = std::time::Instant::now() + crate::clock::FRAME_TIMEOUT;
                windows
                    .iter()
                    .filter(|((owner_id, _window_id), _window)| *owner_id == runtime_id)
                    .map(|(_key, window)| {
                        let frame = next_frame(&window.state);
                        crate::covered::drive(window.handle.into(), &window.state, until, cx);
                        frame
                    })
                    .collect()
            };
            let _ = reply.send(Ok(crate::clock::ClockChange { status, frames }));
        }
        WindowCommand::UiScale { runtime_id, reply } => {
            let result = windows
                .iter_mut()
                .filter(|((owner_id, _window_id), _window)| *owner_id == runtime_id)
                .try_for_each(|(_key, window)| {
                    let ManagedWindow {
                        handle,
                        runtime,
                        min_size,
                        allowance,
                        scaling,
                        ..
                    } = window;
                    let Some((width, height)) = *min_size else {
                        return Ok(());
                    };
                    let scale = runtime.ui_scale();
                    handle
                        .update(cx, |_root, native_window, cx| {
                            crate::ui_scale::fit_minimum_size(
                                native_window,
                                cx,
                                width * scale,
                                height * scale,
                                *allowance,
                                scaling,
                            )
                        })
                        .map_err(|error| error.to_string())
                });
            send_reply(reply, result);
        }
        WindowCommand::Environment(work) => work(cx),
        WindowCommand::StreamRedraw(redraw) => redraw_stream(windows, redraw, cx),
    }
    None
}

/// Draws a streamed image's windows again for its new frame and, after a window's next
/// frame, frees the images it no longer shows.
#[cfg(feature = "real-gpui")]
fn redraw_stream(
    windows: &HashMap<WindowKey, ManagedWindow>,
    redraw: crate::stream::Redraw,
    cx: &mut gpui::App,
) {
    for (&(runtime_id, window_id), window) in windows {
        if !redraw.is_for(runtime_id, &window.runtime, window_id) {
            continue;
        }
        let released = redraw.released(&window.runtime, window_id);
        let view = window.view.clone();
        let _ = window.handle.update(cx, |_root, native_window, cx| {
            view.update(cx, |_view, cx| cx.notify());
            native_window.refresh();
            if !released.is_empty() {
                native_window.on_next_frame(move |native_window, _cx| {
                    for image in released {
                        let _ = native_window.drop_image(image);
                    }
                });
            }
        });
    }
}

/// How many frames an element has to appear in: a dialog draws its contents a frame or two late.
#[cfg(feature = "real-gpui")]
const FRAMES_FOR_FOCUS: u8 = 4;

/// Gives the element `id` the focus after one of the next `frames` frames, or tells the window that it
/// isn't there. The frame that may be on its way now is not one of them: it can be of an older tree.
#[cfg(feature = "real-gpui")]
fn focus_once_drawn(
    window: &mut gpui::Window,
    runtime: SharedRuntime,
    window_id: u64,
    id: String,
    frames: u8,
) {
    window.refresh();
    window.on_next_frame(move |window, cx| {
        let handle = runtime
            .focus_handles
            .lock()
            .ok()
            .and_then(|handles| handles.get(&(window_id, id.clone())).cloned())
            // An element that is gone leaves its handle behind. GPUI finds an action from it only
            // if it was drawn, and this one the app handles everywhere.
            .filter(|handle| window.is_action_available_in(&MenuCommand::default(), handle, cx));
        match handle {
            Some(handle) if frames < FRAMES_FOR_FOCUS => {
                handle.focus(window, cx);
                window.reveal_focus();
            }
            _ if frames > 0 => focus_once_drawn(window, runtime, window_id, id, frames - 1),
            _ => {
                let _ = push_event(&runtime, NativeEvent::FocusMissed { window_id, id });
            }
        }
    });
}

#[cfg(feature = "real-gpui")]
fn set_application_menus(
    runtime_id: u64,
    lines: &[String],
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let specs = parse_menu_lines(lines)?;
    if specs.is_empty() {
        uninstall_menus(windows, cx);
        return Ok(());
    }
    let build = |specs: &[MenuSpec]| -> Vec<gpui::Menu> {
        specs
            .iter()
            .map(|spec| gpui::Menu {
                name: spec.name.clone().into(),
                items: spec
                    .items
                    .iter()
                    .map(|item| match item {
                        MenuItemSpec::Separator => gpui::MenuItem::separator(),
                        MenuItemSpec::Command { label, id, .. } => {
                            gpui::MenuItem::action(label.clone(), MenuCommand { id: id.clone() })
                        }
                    })
                    .collect(),
                disabled: false,
            })
            .collect()
    };
    // Plain keys stay with focused text fields; only chords are bound. A repeated
    // `set_menus` binds only shortcuts it hasn't bound already. Bound at the window's
    // root context, so a focused text field's own binding for the same chord (select
    // all, undo) wins inside it; unscoped bindings would tie with it and, bound later, win.
    #[cfg(feature = "components")]
    let menu_context = Some(std::rc::Rc::new(
        gpui::KeyBindingContextPredicate::Identifier("Root".into()),
    ));
    #[cfg(not(feature = "components"))]
    let menu_context = None;
    let mut shortcuts = Vec::new();
    let installed = cx.default_global::<InstalledMenus>();
    installed.owner = Some(runtime_id);
    installed.commands = specs
        .iter()
        .flat_map(|spec| spec.items.iter())
        .filter_map(|item| match item {
            MenuItemSpec::Command { id, .. } => Some(id.clone()),
            MenuItemSpec::Separator => None,
        })
        .collect();
    for item in specs.iter().flat_map(|spec| spec.items.iter()) {
        if let MenuItemSpec::Command {
            id,
            shortcut: Some(shortcut),
            ..
        } = item
        {
            if !hob_core::window_codec::plain_key_shortcut(shortcut)
                && installed.bound.insert((id.clone(), shortcut.clone()))
            {
                shortcuts.push((gpui_keystrokes(shortcut), id.clone()));
            }
        }
    }
    let menus = build(&specs);

    let bindings = shortcuts
        .into_iter()
        .filter_map(|(shortcut, id)| {
            // `parse_menu_lines` accepted only shortcuts that are keystrokes.
            let action = Box::new(MenuCommand { id });
            gpui::KeyBinding::load(&shortcut, action, menu_context.clone(), false, None, cx).ok()
        })
        .collect::<Vec<_>>();
    cx.bind_keys(bindings);

    #[cfg(feature = "components")]
    {
        let owned = build(&specs).into_iter().map(|menu| menu.owned()).collect();
        gpui_component::GlobalState::global_mut(cx).set_app_menus(owned);
    }

    cx.set_menus(menus);

    // Windows and Linux have no system menu bar: draw gpui-component's inside each window.
    #[cfg(all(feature = "components", not(target_os = "macos")))]
    for window in windows.values().filter(|window| !window.has_process()) {
        window.view.update(cx, |root, cx| {
            match &root.menu_bar {
                Some(menu_bar) => menu_bar.update(cx, |bar, cx| bar.reload(cx)),
                None => root.menu_bar = Some(gpui_component::menu::AppMenuBar::new(cx)),
            }
            cx.notify();
        });
    }
    #[cfg(not(all(feature = "components", not(target_os = "macos"))))]
    let _ = windows;

    Ok(())
}

/// What `set_menus` installed: the runtime they belong to (windows opened afterwards get
/// the in-window menu bar too), their command ids, and the shortcuts already bound (menu
/// command id and shortcut; the keymap keeps them after the menus change).
#[cfg(feature = "real-gpui")]
#[derive(Default)]
struct InstalledMenus {
    owner: Option<u64>,
    commands: std::collections::HashSet<String>,
    bound: std::collections::HashSet<(String, String)>,
}

#[cfg(feature = "real-gpui")]
impl gpui::Global for InstalledMenus {}

/// Whether the installed menus have an item for command `id`.
#[cfg(feature = "real-gpui")]
fn menu_command_installed(cx: &gpui::App, id: &str) -> bool {
    cx.try_global::<InstalledMenus>()
        .is_some_and(|menus| menus.commands.contains(id))
}

/// Removes the menus runtime `runtime_id` installed, which describe its commands: the app
/// outlives a runtime, and the next one's windows must not show them.
#[cfg(feature = "real-gpui")]
fn uninstall_menus_of(
    runtime_id: u64,
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    cx: &mut gpui::App,
) {
    if cx
        .try_global::<InstalledMenus>()
        .is_some_and(|menus| menus.owner == Some(runtime_id))
    {
        uninstall_menus(windows, cx);
    }
}

/// No application menus: none in the system menu bar, no in-window menu bar, and their
/// shortcuts report nothing.
#[cfg(feature = "real-gpui")]
fn uninstall_menus(windows: &mut HashMap<WindowKey, ManagedWindow>, cx: &mut gpui::App) {
    let installed = cx.default_global::<InstalledMenus>();
    installed.owner = None;
    installed.commands.clear();

    #[cfg(feature = "components")]
    gpui_component::GlobalState::global_mut(cx).set_app_menus(Vec::new());

    cx.set_menus(Vec::new());

    #[cfg(all(feature = "components", not(target_os = "macos")))]
    for window in windows.values().filter(|window| !window.has_process()) {
        window.view.update(cx, |root, cx| {
            if root.menu_bar.take().is_some() {
                cx.notify();
            }
        });
    }
    #[cfg(not(all(feature = "components", not(target_os = "macos"))))]
    let _ = windows;
}

/// Gives a newly opened window the in-window menu bar when menus were already set
/// (Windows and Linux; macOS uses the system menu bar).
#[cfg(feature = "real-gpui")]
fn attach_menu_bar(view: &gpui::Entity<ElixirRoot>, cx: &mut gpui::App) {
    #[cfg(all(feature = "components", not(target_os = "macos")))]
    if cx
        .try_global::<InstalledMenus>()
        .is_some_and(|menus| menus.owner.is_some())
    {
        view.update(cx, |root, cx| {
            root.menu_bar = Some(gpui_component::menu::AppMenuBar::new(cx));
            cx.notify();
        });
    }
    #[cfg(not(all(feature = "components", not(target_os = "macos"))))]
    let _ = (view, cx);
}

/// Makes `icon` the application's and every open window's. When that fails nothing has
/// changed: the windows keep the icon they had, and so do windows opened later.
#[cfg(feature = "real-gpui")]
fn replace_app_icon(
    icon: crate::app_icon::AppIcon,
    windows: &HashMap<WindowKey, ManagedWindow>,
    app_icon: &crate::app_icon::SharedIcon,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let open = windows
        .values()
        .filter_map(|window| {
            window
                .handle
                .update(cx, |_root, native_window, _cx| {
                    crate::app_icon::NativeWindow::of(native_window)
                })
                .ok()
                .flatten()
        })
        .collect::<Vec<_>>();
    let mut installed = crate::app_icon::InstalledIcon::new(icon);
    installed.replace_on(&open)?;
    // The previous icon's native icons go only now, when no window shows them.
    *app_icon.borrow_mut() = Some(installed);
    Ok(())
}

/// Releases per-window runtime maps when a window closes (either programmatically or via
/// platform close) so stale input values, focus handles and inspector layers do not leak.
#[cfg(feature = "real-gpui")]
fn forget_window_state(runtime: &SharedRuntime, window_id: u64) {
    runtime.inspector.forget(window_id);
    runtime.tooltips.forget(window_id);
    runtime.announcements.forget(window_id);
    if let Ok(mut bounds) = runtime.element_bounds.lock() {
        bounds.forget_window(window_id);
    }
    let window_input_prefix = format!("hob-input-{window_id}-");
    if let Ok(mut input_values) = runtime.input_values.lock() {
        input_values.retain(|key, _value| !key.starts_with(&window_input_prefix));
    }
    if let Ok(mut text_fields) = runtime.text_fields.lock() {
        text_fields.retain(|(owner, _id), _field| *owner != window_id);
    }
    if let Ok(mut handles) = runtime.focus_handles.lock() {
        handles.retain(|(owner, _id), _handle| *owner != window_id);
    }
    if let Ok(mut bindings) = runtime.focus_bindings.lock() {
        bindings.retain(|(owner, _id), _binding| *owner != window_id);
    }
    if let Ok(mut observers) = runtime.focus_observers.lock() {
        observers.retain(|(owner, _id)| *owner != window_id);
    }
    if let Ok(mut requests) = runtime.focus_requests.lock() {
        requests.retain(|(owner, _id), _req| *owner != window_id);
    }
    if let Ok(mut refocusing) = runtime.refocusing.lock() {
        refocusing.retain(|(owner, _id)| *owner != window_id);
    }
    if let Ok(mut hover) = runtime.item_drag_hover.lock() {
        hover.remove(&window_id);
    }
    if let Ok(mut pending) = runtime.item_drag_pending.lock() {
        pending.remove(&window_id);
    }
    if let Ok(mut held) = runtime.pointer_held.lock() {
        held.retain(|(owner, _id), _instant| *owner != window_id);
    }
}

#[cfg(feature = "real-gpui")]
fn handle_platform_window_closed(
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    platform_id: gpui::WindowId,
) {
    let key = windows
        .iter()
        .find_map(|(key, window)| (window.handle.window_id() == platform_id).then_some(*key));

    if let Some(key) = key {
        if let Some(window) = windows.remove(&key) {
            forget_window_state(&window.runtime, key.1);
            let _ = window_closed(&window.runtime, key.1);
        }
    }
    crate::record::forget(platform_id);
}

#[cfg(feature = "real-gpui")]
fn send_reply(reply: WindowCommandReply, result: Result<(), String>) {
    let _ = reply.send(result);
}

#[cfg(feature = "real-gpui")]
/// Gives the window its new tree; returns the tree's generation.
fn update_gpui_window(
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    tree: Tree,
    acknowledged_events: u64,
    cx: &mut gpui::App,
) -> Result<u64, String> {
    let window = windows
        .get(&key)
        .ok_or_else(|| "unknown_window".to_string())?;
    let generation = window
        .state
        .replace_tree(tree, acknowledged_events)
        .ok_or_else(|| "runtime_lock_failed".to_string())?;

    redraw_gpui_window(window, true, cx).map(|()| generation)
}

/// Draws `window`'s tree again and, for the old path, every other window too.
#[cfg(feature = "real-gpui")]
fn redraw_gpui_window(window: &ManagedWindow, all: bool, cx: &mut gpui::App) -> Result<(), String> {
    let view = window.view.clone();
    window
        .handle
        .update(cx, |_root, native_window, cx| {
            native_window.defer(cx, move |native_window, cx| {
                view.update(cx, |_view, cx| cx.notify());
                native_window.refresh();
                if all {
                    cx.refresh_windows();
                }
            });
        })
        .map_err(|error| error.to_string())
}

/// How long the app may be without the focus before that is told: a window loses it just
/// before the next one gets it.
#[cfg(feature = "real-gpui")]
const FOCUS_SETTLES: std::time::Duration = std::time::Duration::from_millis(100);

/// Tells which window that has a process (`crate::window_process`) has the focus now.
#[cfg(feature = "real-gpui")]
fn follow_focus(
    windows: &HashMap<WindowKey, ManagedWindow>,
    since: Option<u64>,
    cx: &mut gpui::App,
) {
    let active = cx.active_window().map(|active| active.window_id());
    let focused = windows
        .iter()
        .find(|(_key, window)| window.has_process() && Some(window.handle.window_id()) == active)
        .map(|((_runtime_id, window_id), _window)| *window_id);

    if let Some(moved) = crate::window_process::tell_focus(focused, since) {
        let timer = cx.background_executor().timer(FOCUS_SETTLES);
        cx.foreground_executor()
            .spawn(async move {
                timer.await;
                focus_moved(Some(moved));
            })
            .detach();
    }
}

/// Has the focus looked at once what is happening now is done.
#[cfg(feature = "real-gpui")]
fn focus_moved(since: Option<u64>) {
    if let Ok(commands) = crate::runtime::gpui_command_sender() {
        let _ = commands.unbounded_send(WindowCommand::FocusMoved { since });
    }
}

#[cfg(feature = "real-gpui")]
fn await_gpui_frame(
    windows: &HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    timeout: std::time::Duration,
    reply: WindowCommandReply,
    cx: &mut gpui::App,
) {
    use std::sync::atomic::Ordering;

    let Some(window) = windows.get(&key) else {
        send_reply(reply, Err("unknown_window".to_string()));
        return;
    };

    let target = window.state.requested_generation.load(Ordering::Acquire);
    await_generation(
        &window.state.rendered_generation,
        &window.state.frame_waiters,
        target,
        reply,
    );
    let until = std::time::Instant::now() + timeout;
    crate::covered::drive(window.handle.into(), &window.state, until, cx);
}

/// Completes with the first frame of `state`'s window prepared after now: the frame
/// that draws what changed since.
#[cfg(feature = "real-gpui")]
fn next_frame(state: &WindowState) -> std::sync::mpsc::Receiver<Result<(), String>> {
    use std::sync::atomic::Ordering;

    let (reply, receiver) = std::sync::mpsc::sync_channel(1);
    let target = state.scheduled_frame_generation.load(Ordering::Acquire) + 1;
    await_generation(
        &state.completed_frame_generation,
        &state.next_frame_waiters,
        target,
        reply,
    );
    receiver
}

#[cfg(feature = "real-gpui")]
fn gpui_frame_token(
    windows: &HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    reply: WindowGenerationReply,
) {
    use std::sync::atomic::Ordering;

    let result = windows
        .get(&key)
        .map(|window| {
            window
                .state
                .completed_frame_generation
                .load(Ordering::Acquire)
        })
        .ok_or_else(|| "unknown_window".to_string());
    let _ = reply.send(result);
}

#[cfg(all(feature = "real-gpui", any(target_os = "macos", target_os = "linux")))]
pub(crate) fn await_frame_after(
    runtime: &ResourceArc<RuntimeResource>,
    window_id: u64,
    generation: u64,
    timeout: std::time::Duration,
) -> Result<(), String> {
    let (reply, receiver) = std::sync::mpsc::sync_channel(1);
    let command = WindowCommand::AwaitFrameAfter {
        runtime_id: runtime.id,
        window_id,
        generation,
        timeout,
        reply,
    };
    crate::nif::execute_window_command_with_timeout(runtime, command, receiver, timeout)
}

#[cfg(feature = "real-gpui")]
fn await_gpui_frame_after(
    windows: &HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    generation: u64,
    timeout: std::time::Duration,
    reply: WindowCommandReply,
    cx: &mut gpui::App,
) {
    let Some(window) = windows.get(&key) else {
        send_reply(reply, Err("unknown_window".to_string()));
        return;
    };

    await_generation(
        &window.state.completed_frame_generation,
        &window.state.next_frame_waiters,
        generation.saturating_add(1),
        reply,
    );
    let until = std::time::Instant::now() + timeout;
    crate::covered::drive(window.handle.into(), &window.state, until, cx);
}

#[cfg(feature = "real-gpui")]
fn close_gpui_window(
    windows: &mut HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let window = windows
        .remove(&key)
        .ok_or_else(|| "unknown_window".to_string())?;
    let runtime = window.runtime.clone();
    forget_window_state(&runtime, key.1);
    close_managed_window(window, cx)?;
    window_closed(&runtime, key.1)
}

/// Tells whoever hears `runtime`'s events that window `window_id` is gone: with an event, or,
/// if the window has a process, by ending its queue. That process is told to look, unless it was
/// the one that closed the window.
#[cfg(feature = "real-gpui")]
fn window_closed(runtime: &SharedRuntime, window_id: u64) -> Result<(), String> {
    if runtime.own_window.is_none() {
        return push_event(runtime, NativeEvent::WindowClosed { window_id })
            .map_err(|_error| "hob_runtime_stopped".to_string());
    }
    crate::window_process::window_taken_away(runtime, window_id);
    focus_moved(None);
    Ok(())
}

#[cfg(feature = "real-gpui")]
fn activate_gpui_window(
    windows: &HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    focus: bool,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let window = windows
        .get(&key)
        .ok_or_else(|| "unknown_window".to_string())?;
    if focus {
        // Takes focus. On Windows gpui's activate sends a synthetic input (SendInput) so that
        // SetForegroundWindow is allowed from the background.
        cx.activate(true);
    }
    window
        .handle
        .update(cx, |_root, native_window, _cx| {
            if focus {
                native_window.activate_window()
            } else if !native_window.is_window_active() {
                // Taskbar flash (Windows), Dock bounce (macOS), urgency hint (Linux).
                native_window.request_attention()
            }
        })
        .map_err(|error| error.to_string())
}

/// Dispatches `inputs` into a window in order, as its platform window would deliver them:
/// through the window, not the root view (listeners update the root view themselves).
/// A keystroke goes to key bindings first and then, as typing does, the focused input.
/// A file drag leaving a window that has closed meanwhile (an app's drag-enter handler
/// may close it) ends the app's drag of those files, which nothing else would end.
#[cfg(feature = "real-gpui")]
fn inject_gpui_input(
    windows: &HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    inputs: Vec<crate::inspect::InjectedAction>,
    cx: &mut gpui::App,
) -> Result<(), String> {
    use crate::inspect::InjectedAction;

    let leaving = matches!(
        inputs[..],
        [InjectedAction::Platform(gpui::PlatformInput::FileDrop(
            gpui::FileDropEvent::Exited
        ))]
    );
    let Some(window) = windows.get(&key) else {
        if leaving {
            cx.end_external_paths_drag();
            return Ok(());
        }
        return Err("unknown_window".to_string());
    };
    let runtime = window.runtime.clone();
    let view = window.view.clone();
    let handle: gpui::AnyWindowHandle = window.handle.into();
    let window_id = handle.window_id();
    let result = handle
        .update(cx, |_root, native_window, cx| {
            for input in inputs {
                match input {
                    InjectedAction::Platform(input) => {
                        let input = crate::inspect::to_window_position(
                            input,
                            content_bounds(native_window).origin,
                        );
                        crate::headless::note_input(window_id, &input);
                        native_window.dispatch_event(input, cx);
                    }
                    // Pressed and released, as a keyboard does: a focused button
                    // activates on the release of Enter or Space. The release comes on a
                    // later turn of the main loop, as the platform's does, once what the
                    // press started (a text field's edit) has run.
                    InjectedAction::Keystroke(keystroke) => {
                        native_window.dispatch_keystroke(keystroke.clone(), cx);
                        native_window
                            .spawn(cx, async move |cx| {
                                let _ = cx.update(|window, cx| {
                                    window.dispatch_event(
                                        gpui::PlatformInput::KeyUp(gpui::KeyUpEvent { keystroke }),
                                        cx,
                                    )
                                });
                            })
                            .detach();
                    }
                    // A key down without its release, a first press or an auto-repeat of
                    // the key held down; `key_up` releases it.
                    InjectedAction::KeyDown { keystroke, is_held } => {
                        native_window.dispatch_key_down(keystroke, is_held, cx);
                    }
                    InjectedAction::Resize(size) => {
                        let size = window_size_for_content(native_window, size);
                        native_window.resize(size)
                    }
                    InjectedAction::Activate => {
                        cx.activate(true);
                        native_window.activate_window();
                    }
                    InjectedAction::Focus(id) => {
                        let focus = runtime
                            .focus_handles
                            .lock()
                            .ok()
                            .and_then(|handles| handles.get(&(key.1, id.clone())).cloned())
                            .ok_or_else(|| format!("not_focusable: {id}"))?;
                        focus.focus(native_window, cx);
                    }
                    InjectedAction::Blur => native_window.blur(cx),
                    InjectedAction::Window(op) => {
                        crate::window_state::apply(native_window, cx, op)?;
                        view.update(cx, |root, cx| root.report_window_state(native_window, cx));
                    }
                    // The collection scrolls when it next renders.
                    InjectedAction::Reveal {
                        collection,
                        position,
                    } => {
                        runtime
                            .inspector
                            .request_reveal(key.1, collection, position);
                        view.update(cx, |_root, cx| cx.notify());
                    }
                    // Through the input handler of the focused element, as the platform's
                    // input method edits it.
                    InjectedAction::Compose(composition) => native_window
                        .with_input_handler(cx, |handler, window, cx| {
                            composition.apply(handler, window, cx)
                        })
                        .ok_or_else(|| {
                            "no_text_input: nothing focused in the window takes text input"
                                .to_string()
                        })??,
                }
            }
            Ok(())
        })
        .map_err(|error| error.to_string());
    if result.is_err() && leaving {
        cx.end_external_paths_drag();
        return Ok(());
    }
    result?
}

/// What `prompt_path` asks for: `mode` is `open` (one file), `open_many`, `folder` or `save`
/// (a new file's path, starting in `directory` with `name` filled in).
#[derive(Debug)]
pub(crate) struct PathRequest {
    pub(crate) event: String,
    pub(crate) mode: String,
    pub(crate) directory: String,
    pub(crate) name: String,
}

#[cfg(feature = "real-gpui")]
fn prompt_path(
    windows: &HashMap<WindowKey, ManagedWindow>,
    key: WindowKey,
    request: PathRequest,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let window = windows
        .get(&key)
        .ok_or_else(|| "unknown_window".to_string())?;
    let runtime = window.runtime.clone();
    let PathRequest {
        event,
        mode,
        directory,
        name,
    } = request;
    let kind = match mode.as_str() {
        "save" => gpui::PathDialogKind::Save,
        "folder" => gpui::PathDialogKind::Folders,
        "open" | "open_many" => gpui::PathDialogKind::Files,
        other => return Err(format!("unknown_path_mode: {other}")),
    };
    let saves = kind == gpui::PathDialogKind::Save;
    let dialog = gpui::PathDialog {
        parent: Some(window.handle.into()),
        kind,
        multiple: mode == "open_many",
        button: None,
        start: (saves && !directory.is_empty()).then(|| directory.into()),
        name: (saves && !name.is_empty()).then_some(name),
        types: Vec::new(),
    };
    let chosen = crate::file_dialogs::show(dialog, cx);

    let window_id = key.1;
    cx.foreground_executor()
        .spawn(async move {
            // A dialog the system couldn't show reads as cancelled; the reason goes to stderr.
            let value = match chosen.await {
                // A name that isn't valid Unicode can't travel as text without becoming a
                // different name, so it reads as cancelled rather than naming another file.
                Ok(Some(paths)) => match paths
                    .into_iter()
                    .map(|path| path.into_os_string().into_string())
                    .collect::<Result<Vec<_>, _>>()
                {
                    Ok(paths) => EventValue::Strings(paths),
                    Err(path) => {
                        eprintln!("hob: chosen path isn't valid Unicode: {path:?}");
                        EventValue::Nil
                    }
                },
                Ok(None) => EventValue::Nil,
                Err(error) => {
                    eprintln!("hob: path dialog failed: {error}");
                    EventValue::Nil
                }
            };
            let _ = push_event(
                &runtime,
                NativeEvent::Input {
                    kind: InputKind::Change,
                    window_id,
                    event,
                    value: Some(value),
                    masked: false,
                },
            );
        })
        .detach();
    Ok(())
}

#[cfg(feature = "real-gpui")]
fn close_managed_window(window: ManagedWindow, cx: &mut gpui::App) -> Result<(), String> {
    window
        .handle
        .update(cx, |_root, native_window, _cx| {
            native_window.remove_window()
        })
        .map_err(|error| error.to_string())
}

/// The size a window opens with, in points. That of a place is in points already
/// (`crate::window_place`), but may be less than the minimum has become since. `fit_to_work_area` has the
/// last word.
#[cfg(feature = "real-gpui")]
fn opening_size(
    (width, height): (f32, f32),
    scale: f32,
    min_size: Option<(f32, f32)>,
    placed: bool,
) -> (f32, f32) {
    if placed {
        let (min_width, min_height) = min_size.unwrap_or_default();
        (width.max(min_width), height.max(min_height))
    } else {
        (width * scale, height * scale)
    }
}

#[cfg(feature = "real-gpui")]
struct WindowOpenConfig {
    title: String,
    window_id: u64,
    width: f32,
    height: f32,
    min_size: Option<(f32, f32)>,
    resizable: bool,
    content_chrome: bool,
    close_request: bool,
    focus: bool,
    blur: bool,
    appearance: bool,
    /// The root view hears the window's state change (`:state`).
    state_changes: bool,
    /// The application identity's id: the X11 WM_CLASS / Wayland app_id a Linux desktop
    /// entry's StartupWMClass matches.
    app_id: Option<String>,
    /// The application icon for X11's `_NET_WM_ICON` (`crate::app_icon`).
    icon: Option<Arc<image::RgbaImage>>,
}

#[cfg(feature = "real-gpui")]
fn open_gpui_window(
    config: WindowOpenConfig,
    window_state: SharedWindow,
    runtime: SharedRuntime,
    cx: &mut gpui::App,
) -> (OpenTask, gpui::Entity<ElixirRoot>) {
    use gpui::{
        px, size, AppContext, Bounds, TitlebarOptions, WindowBounds, WindowDecorations,
        WindowOptions,
    };

    let WindowOpenConfig {
        title,
        window_id,
        width,
        height,
        min_size,
        resizable,
        content_chrome,
        close_request,
        focus,
        blur,
        appearance,
        state_changes,
        app_id,
        icon,
    } = config;
    // Fit the requested size into the work area of its display, the primary one for a window that
    // has no place yet (minus the taskbar,
    // dock or panels, a margin, and room for a title bar the system draws) and center its
    // frame there, so all of a 1440x900 window, or a 1280x800 one at a UI scale of 1.5,
    // can be reached on a 1280x800 screen.
    let allowance = Allowance::new(content_chrome);
    let display = crate::ui_scale::chosen_display(cx).or_else(|| {
        let at = window_state.opens_at.as_ref()?;
        crate::window_place::other_display(cx, at)
    });
    let opening = crate::ui_scale::opening_area(cx, display.as_ref(), allowance.title_bar);
    let (width, height, min_size) = fit_to_work_area(
        width,
        height,
        min_size,
        opening.map(|([_x, _y, work_width, work_height], _title_bar)| (work_width, work_height)),
        allowance,
    );
    let bounds = match opening {
        Some((work, title_bar)) => {
            let (x, y) = centered_in_work_area(work, (width, height), title_bar);
            Bounds::new(gpui::point(px(x), px(y)), size(px(width), px(height)))
        }
        None => Bounds::centered(None, size(px(width), px(height)), cx),
    };
    let window_min_size = min_size.map(|(width, height)| size(px(width), px(height)));
    let titlebar = content_chrome.then(|| TitlebarOptions {
        title: Some(title.clone().into()),
        appears_transparent: true,
        traffic_light_position: Some(gpui::point(px(9.0), px(9.0))),
    });
    let titlebar = if content_chrome {
        titlebar
    } else {
        Some(TitlebarOptions {
            title: Some(title.clone().into()),
            ..Default::default()
        })
    };
    let window_decorations = content_chrome.then_some(WindowDecorations::Client);
    let view = cx.new(|_cx| {
        ElixirRoot::new(
            window_state,
            runtime.clone(),
            window_id,
            focus,
            blur,
            appearance,
        )
        .reporting_state(state_changes)
    });
    let view_for_root = view.clone();

    let task = cx.open_window(
        WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(bounds)),
            display_id: display.map(|display| display.id()),
            is_resizable: resizable,
            window_min_size,
            titlebar,
            app_owns_titlebar_drag: content_chrome,
            window_decorations,
            app_id,
            icon,
            // `Hob.Windows` asks for the focus itself, once the window is open.
            focus: runtime.own_window.is_none(),
            ..Default::default()
        },
        move |native_window, cx| {
            #[cfg(target_os = "macos")]
            crate::os_accessibility::forward_focus();
            native_window.set_window_title(&title);
            crate::window_state::opened(native_window, cx);
            crate::record::register(
                native_window.window_handle().window_id(),
                &runtime,
                window_id,
            );
            if close_request {
                let runtime = runtime.clone();
                native_window.on_window_should_close(cx, move |_window, _cx| {
                    let _ = push_event(&runtime, NativeEvent::WindowCloseRequest { window_id });
                    false
                });
            }
            native_window_root(view_for_root.clone(), native_window, cx)
        },
    );
    (task, view)
}

#[cfg(feature = "components")]
fn native_window_root(
    view: gpui::Entity<ElixirRoot>,
    native_window: &mut gpui::Window,
    cx: &mut gpui::App,
) -> gpui::Entity<NativeWindowRoot> {
    use gpui::AppContext;

    cx.new(|cx| gpui_component::Root::new(view, native_window, cx))
}

#[cfg(not(feature = "components"))]
fn native_window_root(
    view: gpui::Entity<ElixirRoot>,
    _native_window: &mut gpui::Window,
    _cx: &mut gpui::App,
) -> gpui::Entity<NativeWindowRoot> {
    view
}

/// Room left above a window's content for a title bar the system draws (macOS 28 points,
/// Windows about 31, X11 window managers' frames 30 to 45): its real height is known only
/// once the window is on screen.
const SYSTEM_TITLE_BAR: f32 = 40.0;

/// What a window leaves free of its screen's work area, whether it opens or grows to its
/// minimum at a new UI scale: a `margin` at every edge and room for a `title_bar` the
/// system draws above its content (none when the window draws its own chrome), in window
/// points, so a window never grows larger than it would open.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Allowance {
    pub(crate) margin: f32,
    pub(crate) title_bar: f32,
}

impl Allowance {
    pub(crate) fn new(content_chrome: bool) -> Self {
        Self {
            margin: 8.0,
            title_bar: if content_chrome {
                0.0
            } else {
                SYSTEM_TITLE_BAR
            },
        }
    }

    /// The allowance in units `scale` of which make a window point.
    pub(crate) fn scaled(self, scale: f32) -> Self {
        Self {
            margin: self.margin * scale,
            title_bar: self.title_bar * scale,
        }
    }
}

/// The title bar a window opens with and where the platform puts it: `height` above the
/// content, of which `above_origin` lies above the origin the window opens at (none where
/// the frame's top-left corner goes to the origin, half on Windows, where GPUI spreads the
/// frame evenly around the bounds it opens with).
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct TitleBarPlacement {
    pub(crate) height: f32,
    pub(crate) above_origin: f32,
}

/// Where a window of `size` (its content, with `title_bar` above it) opens: the origin
/// that centers its frame in `work` (`[x, y, width, height]`), the frame's top-left
/// corner inside it.
pub(crate) fn centered_in_work_area(
    work: [f32; 4],
    size: (f32, f32),
    title_bar: TitleBarPlacement,
) -> (f32, f32) {
    let [x, y, width, height] = work;
    (
        (x + (width - size.0) / 2.0).max(x),
        (y + (height - size.1 - title_bar.height) / 2.0).max(y) + title_bar.above_origin,
    )
}

/// Shrinks a requested window size (and minimum size) to fit a work area of `work`
/// logical pixels, less `allowance`. Without a known work area the request is kept.
pub(crate) fn fit_to_work_area(
    width: f32,
    height: f32,
    min_size: Option<(f32, f32)>,
    work: Option<(f32, f32)>,
    allowance: Allowance,
) -> (f32, f32, Option<(f32, f32)>) {
    match work {
        Some((work_width, work_height)) if work_width > 0.0 && work_height > 0.0 => {
            let max_width = (work_width - 2.0 * allowance.margin).max(320.0);
            let max_height =
                (work_height - 2.0 * allowance.margin - allowance.title_bar).max(240.0);
            let min_size = min_size.map(|(w, h)| (w.min(max_width), h.min(max_height)));
            (width.min(max_width), height.min(max_height), min_size)
        }
        _ => (width, height, min_size),
    }
}

#[cfg(all(test, feature = "real-gpui"))]
mod opening_size_tests {
    use super::opening_size;

    #[test]
    fn a_place_is_not_scaled_and_the_minimum_is() {
        let min = Some((600.0, 200.0));
        assert_eq!(
            opening_size((400.0, 300.0), 1.5, None, false),
            (600.0, 450.0)
        );
        assert_eq!(
            opening_size((400.0, 300.0), 1.5, None, true),
            (400.0, 300.0)
        );
        assert_eq!(opening_size((400.0, 300.0), 1.5, min, true), (600.0, 300.0));
    }
}

#[cfg(all(test, feature = "real-gpui"))]
mod decoration_fit_tests {
    use super::{decoration_fit, gpui};
    use gpui::{px, size, Edges, Pixels};

    fn decorated(tiled_left: bool) -> Edges<Pixels> {
        Edges {
            left: if tiled_left { px(0.0) } else { px(13.0) },
            ..Edges::all(px(13.0))
        }
    }

    #[test]
    fn decorations_appearing_or_going_resize_the_window_by_them() {
        let opened = decoration_fit(
            true,
            size(px(301.), px(203.)),
            Edges::default(),
            decorated(false),
        );
        assert_eq!(opened.resize, Some(size(px(327.), px(229.))));
        assert_eq!(opened.sized_for, decorated(false));

        let server = decoration_fit(
            true,
            size(px(327.), px(229.)),
            decorated(false),
            Edges::default(),
        );
        assert_eq!(server.resize, Some(size(px(301.), px(203.))));
    }

    #[test]
    fn tiling_maximizing_and_restoring_never_resize() {
        let mut sized_for = decorated(false);
        for _round in 0..2 {
            // Snapped to the left edge: the window system sizes it, its left has no shadow.
            let snapped =
                decoration_fit(false, size(px(640.), px(1024.)), sized_for, decorated(true));
            assert_eq!(snapped.resize, None);
            // Restored to its floating size, which already has room for the decorations.
            let unsnapped = decoration_fit(
                true,
                size(px(327.), px(229.)),
                snapped.sized_for,
                decorated(false),
            );
            assert_eq!(unsnapped.resize, None);
            // Maximized (no decorations at all) and restored.
            let maximized = decoration_fit(
                false,
                size(px(1280.), px(1024.)),
                unsnapped.sized_for,
                Edges::default(),
            );
            assert_eq!(maximized.resize, None);
            let restored = decoration_fit(
                true,
                size(px(327.), px(229.)),
                maximized.sized_for,
                decorated(false),
            );
            assert_eq!(restored.resize, None);
            sized_for = restored.sized_for;
        }
        assert_eq!(sized_for, decorated(false));
    }
}

#[cfg(test)]
mod fit_tests {
    use super::{centered_in_work_area, fit_to_work_area, Allowance, TitleBarPlacement};

    const TITLE_BAR_AT_ORIGIN: TitleBarPlacement = TitleBarPlacement {
        height: 40.0,
        above_origin: 0.0,
    };

    #[test]
    fn a_window_opens_centered_in_the_work_area_with_its_title_bar() {
        // A 1280x800 screen with a 32-point panel at the top: a 1264x712 window and its
        // 40-point title bar, which goes where the window opens, sit 8 points in from the
        // work area's edges.
        assert_eq!(
            centered_in_work_area(
                [0.0, 32.0, 1280.0, 768.0],
                (1264.0, 712.0),
                TITLE_BAR_AT_ORIGIN
            ),
            (8.0, 40.0)
        );
        // Windows spreads the frame around the bounds: half the title bar goes above the
        // origin, which moves down by it.
        assert_eq!(
            centered_in_work_area(
                [0.0, 32.0, 1280.0, 768.0],
                (1264.0, 712.0),
                TitleBarPlacement {
                    height: 40.0,
                    above_origin: 20.0
                }
            ),
            (8.0, 60.0)
        );
        // No title bar (X11 without a window manager, or the app's own chrome): the
        // content itself is centered, as far from the bottom as from the top.
        let none = TitleBarPlacement {
            height: 0.0,
            above_origin: 0.0,
        };
        assert_eq!(
            centered_in_work_area([0.0, 0.0, 1280.0, 800.0], (1264.0, 744.0), none),
            (8.0, 28.0)
        );
        // Larger than the work area (a minimum it can't shrink below): its top-left
        // corner stays in it.
        assert_eq!(
            centered_in_work_area([0.0, 32.0, 1280.0, 768.0], (1400.0, 900.0), none),
            (0.0, 32.0)
        );
    }

    #[test]
    fn large_windows_shrink_to_the_work_area_less_the_allowance() {
        let allowance = Allowance::new(false);
        let (w, h, min) = fit_to_work_area(
            1440.0,
            900.0,
            Some((900.0, 600.0)),
            Some((1024.0, 768.0)),
            allowance,
        );
        assert_eq!((w, h), (1008.0, 712.0));
        assert_eq!(min, Some((900.0, 600.0)));

        // A window drawing its own title bar needs no room for the system's.
        let (w, h, _min) = fit_to_work_area(
            1440.0,
            900.0,
            None,
            Some((1024.0, 768.0)),
            Allowance::new(true),
        );
        assert_eq!((w, h), (1008.0, 752.0));
    }

    #[test]
    fn minimum_size_never_exceeds_the_work_area() {
        let (_, _, min) = fit_to_work_area(
            800.0,
            600.0,
            Some((900.0, 700.0)),
            Some((800.0, 640.0)),
            Allowance::new(false),
        );
        assert_eq!(min, Some((784.0, 584.0)));
    }

    #[test]
    fn unknown_work_area_keeps_the_request() {
        assert_eq!(
            fit_to_work_area(1440.0, 900.0, None, None, Allowance::new(false)),
            (1440.0, 900.0, None)
        );
    }
}

#[cfg(all(test, feature = "real-gpui"))]
mod file_drag_tests {
    use super::inject_gpui_input;
    use crate::gpui;
    use crate::inspect::InjectedAction;
    use std::collections::HashMap;

    struct Blank;

    impl gpui::Render for Blank {
        fn render(
            &mut self,
            _window: &mut gpui::Window,
            _cx: &mut gpui::Context<Self>,
        ) -> impl gpui::IntoElement {
            use gpui::Styled;
            gpui::div().size_full()
        }
    }

    fn exit() -> Vec<InjectedAction> {
        vec![InjectedAction::Platform(gpui::PlatformInput::FileDrop(
            gpui::FileDropEvent::Exited,
        ))]
    }

    #[gpui::test]
    fn a_drag_whose_window_closed_ends_when_it_leaves(cx: &mut gpui::TestAppContext) {
        use gpui::{point, px, size, IntoElement};

        let (view, cx) = cx.add_window_view(|_window, _cx| Blank);
        cx.draw(
            point(px(0.0), px(0.0)),
            size(px(200.0), px(120.0)),
            |_window, _cx| view.clone().into_any_element(),
        );
        cx.simulate_event(gpui::FileDropEvent::Entered {
            position: point(px(20.0), px(20.0)),
            paths: gpui::ExternalPaths(smallvec::smallvec![std::path::PathBuf::from("/a")]),
        });
        cx.update(|window, _cx| window.remove_window());
        cx.run_until_parked();
        // The window is gone, the drag of its files is not.
        assert!(cx.cx.update(|cx| cx.has_active_drag()));

        // Other input for a window that is gone is refused; leaving ends the drag.
        let no_windows = HashMap::new();
        let blur = vec![InjectedAction::Blur];
        assert_eq!(
            cx.cx
                .update(|cx| inject_gpui_input(&no_windows, (1, 7), blur, cx)),
            Err("unknown_window".to_string())
        );
        assert!(cx.cx.update(|cx| cx.has_active_drag()));
        assert_eq!(
            cx.cx
                .update(|cx| inject_gpui_input(&no_windows, (1, 7), exit(), cx)),
            Ok(())
        );
        assert!(!cx.cx.update(|cx| cx.has_active_drag()));
    }
}

#[cfg(all(test, feature = "real-gpui"))]
mod dialog_drop_tests {
    use super::{ElementNode, ElixirRoot, WindowState};
    use crate::runtime::RuntimeState;
    use std::sync::Arc;

    #[test]
    fn dropping_a_dialog_root_clears_its_input_values_without_touching_others() {
        let runtime = Arc::new(RuntimeState::new());
        {
            let mut values = runtime.input_values.lock().unwrap();
            values.insert("dialog-input".to_string(), "draft".to_string());
            values.insert("main-input".to_string(), "keep".to_string());
        }

        let window_state = Arc::new(WindowState::new(ElementNode::empty_root(), Vec::new()));
        let mut root = ElixirRoot::new(window_state, runtime.clone(), 1, false, false, false);
        root.inspect_layer = 1;
        root.tracked_input_ids.insert("dialog-input".to_string());
        drop(root);

        let values = runtime.input_values.lock().unwrap();
        assert!(!values.contains_key("dialog-input"));
        assert_eq!(values.get("main-input").map(String::as_str), Some("keep"));
    }
}

#[cfg(all(test, feature = "components"))]
mod theme_tests {
    use super::*;
    use crate::app_theme::{is_dark, stop_following, want, Appearance, Given};
    use hob_core::theme::Palette;

    /// What a real window can't show: X hides a first picture in the wrong colours behind the next.
    #[gpui::test]
    fn the_theme_is_there_before_a_window_draws(cx: &mut gpui::TestAppContext) {
        cx.update(gpui_component::init);
        want(Appearance::Dark, Given::default(), Given::default());
        let (reply, _opened) = std::sync::mpsc::sync_channel(1);
        let open = WindowCommand::Open {
            runtime_id: 1,
            title: "first".into(),
            window_id: 1,
            width: 300.0,
            height: 200.0,
            min_size: None,
            resizable: true,
            content_chrome: false,
            close_request: false,
            focus: false,
            blur: false,
            appearance: false,
            state_changes: false,
            window_state: Arc::new(crate::WindowState::new(
                crate::ElementNode::empty_root(),
                Vec::new(),
            )),
            runtime: Arc::new(crate::runtime::RuntimeState::new()),
            reply,
        };
        cx.update(|cx| {
            assert!(!is_dark(cx));
            let opening = handle_window_command(
                open,
                &mut Default::default(),
                &mut None,
                &Default::default(),
                cx,
            );
            assert!(opening.is_some());
            assert!(is_dark(cx));
            assert_eq!(Palette::installed(), Palette::DARK);
        });
        stop_following();
    }
}

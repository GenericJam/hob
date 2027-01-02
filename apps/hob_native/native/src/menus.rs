//! The menus of a window that has a process (`Hob.Menu`), as its last frame described them.
//!
//! On Windows and Linux they are a bar inside the window, gpui-component's (`AppMenuBar::of`). On
//! macOS there is one bar for the app, the system's: it shows the menus of the window that has the
//! focus, and keeps those of the last one while none is open, for Quit.
//!
//! What an item does besides being a click is its `does`, `t:Hob.Menu.os_action/0`.

use crate::element::event::emit_click_event_with_modifiers;
#[cfg(feature = "components")]
use crate::event::click_modifiers;
use crate::window::{gpui_keystrokes, CommandBinding, ElixirRoot};
use crate::window_state::{apply, WindowOp};
use crate::{gpui, push_event, quitting, NativeEvent, SharedRuntime};
#[cfg(feature = "components")]
use gpui_component::menu::{AppMenuBar, BarMenu, PopupMenu, PopupMenuItem};
use rustler::{NifMap, NifTaggedEnum};
use std::{collections::HashSet, rc::Rc};

/// The byte in the label where the letter is that chooses an entry, and that letter in lower case.
type Letter = Option<(usize, String)>;

#[derive(Clone, Debug, PartialEq, NifMap)]
pub(crate) struct Menu {
    label: String,
    letter: Letter,
    items: Vec<Entry>,
}

#[derive(Clone, Debug, PartialEq, NifTaggedEnum)]
pub(crate) enum Entry {
    Separator,
    Item(Item),
    Submenu(Submenu),
    /// The Services of macOS, by its label.
    Services(String),
}

#[derive(Clone, Debug, PartialEq, NifMap)]
pub(crate) struct Submenu {
    label: String,
    letter: Letter,
    disabled: bool,
    /// Its icon (`crate::icon`).
    drawing: Option<String>,
    items: Vec<Entry>,
}

#[derive(Clone, Debug, PartialEq, NifMap)]
pub(crate) struct Item {
    label: String,
    letter: Letter,
    tag: String,
    key: Option<String>,
    checked: bool,
    disabled: bool,
    /// Its icon (`crate::icon`).
    drawing: Option<String>,
    does: Option<String>,
}

/// The window an item belongs to.
#[derive(Clone)]
pub(crate) struct Owner {
    pub(crate) root: gpui::WeakEntity<ElixirRoot>,
    pub(crate) runtime: SharedRuntime,
    pub(crate) window_id: u64,
}

/// An item chosen in the menu bar of macOS. It has all that tells the item from another: GPUI keeps the
/// shortcuts of menus that are gone.
#[derive(Clone, PartialEq, Debug, Default, gpui::Action)]
#[action(namespace = hob, no_json)]
pub(crate) struct ChosenInMenu {
    tag: String,
    key: Option<String>,
    does: Option<String>,
}

impl ChosenInMenu {
    fn of(item: &Item) -> Self {
        Self {
            tag: item.tag.clone(),
            key: item.key.clone(),
            does: item.does.clone(),
        }
    }

    pub(crate) fn quits(&self) -> bool {
        self.does.as_deref() == Some("quit")
    }

    /// The item, if it is there and can be chosen.
    pub(crate) fn find(&self, menus: &[Menu]) -> Option<Item> {
        items(menus).find(|item| Self::of(item) == *self).cloned()
    }
}

/// Every item, whether it can be chosen or not.
fn all_items(entries: &[Entry]) -> Box<dyn Iterator<Item = &Item> + '_> {
    Box::new(entries.iter().flat_map(|entry| match entry {
        Entry::Item(item) => Box::new(std::iter::once(item)),
        Entry::Submenu(submenu) => all_items(&submenu.items),
        _ => Box::new(std::iter::empty()) as Box<dyn Iterator<Item = &Item>>,
    }))
}

/// The items that can be chosen: neither they nor a menu around them is disabled.
fn items(menus: &[Menu]) -> Box<dyn Iterator<Item = &Item> + '_> {
    fn of(entries: &[Entry]) -> Box<dyn Iterator<Item = &Item> + '_> {
        Box::new(entries.iter().flat_map(|entry| match entry {
            Entry::Item(item) if !item.disabled => Box::new(std::iter::once(item)),
            Entry::Submenu(submenu) if !submenu.disabled => of(&submenu.items),
            _ => Box::new(std::iter::empty()) as Box<dyn Iterator<Item = &Item>>,
        }))
    }
    Box::new(menus.iter().flat_map(|menu| of(&menu.items)))
}

/// The item with a `does` that has this shortcut. The others are among the window's commands.
pub(crate) fn by_key(menus: &[Menu], keystroke: &gpui::Keystroke) -> Option<Item> {
    items(menus)
        .filter(|item| item.does.is_some())
        .find(|item| {
            item.key
                .as_deref()
                .and_then(|key| CommandBinding::tagged(String::new(), key).ok())
                .is_some_and(|command| command.matches(keystroke))
        })
        .cloned()
}

/// Does what `item` is for. `held` are the keys of a click with the mouse.
pub(crate) fn choose(
    item: &Item,
    held: Vec<String>,
    owner: &Owner,
    window: &mut gpui::Window,
    cx: &mut gpui::App,
) {
    let click = || {
        emit_click_event_with_modifiers(&owner.runtime, owner.window_id, &item.tag, held.clone())
    };
    match item.does.as_deref() {
        Some("quit") => {
            quitting::tell(quitting::Quit::User);
        }
        Some("close_window") => {
            let window_id = owner.window_id;
            let _ = push_event(
                &owner.runtime,
                NativeEvent::WindowCloseRequest { window_id },
            );
        }
        Some("minimize") => {
            let _ = apply(window, cx, WindowOp::Minimize);
        }
        Some("zoom") => {
            let maximized = crate::window_state::state(window, cx).maximized;
            let _ = apply(window, cx, WindowOp::Maximize(!maximized));
        }
        Some("hide") => cx.hide(),
        Some("hide_others") => cx.hide_other_apps(),
        Some("show_all") => cx.unhide_other_apps(),
        Some("bring_all_to_front") => cx.activate(true),
        Some(edit) => {
            let editing = owner
                .root
                .upgrade()
                .is_some_and(|root| root.read(cx).editable_input_focused(window, cx));
            let done = dispatch_edit(edit, window, cx);
            // Text that is selected outside a field can be copied too, and the app hears of it: it
            // may have something of its own selected.
            if !(editing && done) {
                click();
            }
        }
        None => click(),
    }
}

/// For a shortcut: once the key has been handled, and not while the root is borrowed.
pub(crate) fn choose_by_key(
    item: &Item,
    owner: Owner,
    window: &mut gpui::Window,
    cx: &mut gpui::App,
) {
    let item = item.clone();
    window.defer(cx, move |window, cx| {
        choose(&item, Vec::new(), &owner, window, cx)
    });
}

/// Whether something that has the focus takes this editing action.
fn dispatch_edit(edit: &str, window: &mut gpui::Window, cx: &mut gpui::App) -> bool {
    use crate::input as primitive;

    let mut actions: Vec<Box<dyn gpui::Action>> = Vec::new();
    match edit {
        "cut" => actions.push(Box::new(primitive::Cut)),
        "copy" => actions.push(Box::new(primitive::Copy)),
        "paste" => actions.push(Box::new(primitive::Paste)),
        "select_all" => actions.push(Box::new(primitive::SelectAll)),
        _ => {}
    }
    #[cfg(feature = "components")]
    {
        use gpui_base::input as component;
        match edit {
            "undo" => actions.push(Box::new(component::Undo)),
            "redo" => actions.push(Box::new(component::Redo)),
            "cut" => actions.push(Box::new(component::Cut)),
            "copy" => actions.push(Box::new(component::Copy)),
            "paste" => actions.push(Box::new(component::Paste)),
            "select_all" => actions.push(Box::new(component::SelectAll)),
            _ => {}
        }
    }
    let action = actions
        .into_iter()
        .find(|action| window.is_action_available(action.as_ref(), cx));
    match action {
        Some(action) => {
            window.dispatch_action(action, cx);
            true
        }
        None => false,
    }
}

/// Shows `menus` in the window's own bar, or takes the bar away.
#[cfg(feature = "components")]
pub(crate) fn show_in_window(
    bar: &mut Option<gpui::Entity<AppMenuBar>>,
    menus: &[Menu],
    owner: &Owner,
    cx: &mut gpui::App,
) {
    let menus = menus
        .iter()
        .map(|menu| {
            let (items, owner) = (menu.items.clone(), owner.clone());
            BarMenu {
                title: menu.label.clone().into(),
                letter: shared(&menu.letter),
                build: Rc::new(move |popup, window, cx| fill(popup, &items, &owner, window, cx)),
            }
        })
        .collect::<Vec<_>>();
    match bar {
        _ if menus.is_empty() => *bar = None,
        Some(bar) => bar.update(cx, |bar, cx| bar.set_own(menus, cx)),
        None => *bar = Some(AppMenuBar::of(menus, cx)),
    }
}

#[cfg(feature = "components")]
fn shared(letter: &Letter) -> Option<(usize, gpui::SharedString)> {
    letter
        .as_ref()
        .map(|(at, letter)| (*at, letter.clone().into()))
}

#[cfg(feature = "components")]
fn fill(
    popup: PopupMenu,
    entries: &[Entry],
    owner: &Owner,
    window: &mut gpui::Window,
    cx: &mut gpui::Context<PopupMenu>,
) -> PopupMenu {
    entries.iter().fold(popup, |popup, entry| match entry {
        Entry::Separator => popup.separator(),
        Entry::Item(item) => popup.item(popup_item(item, owner)),
        Entry::Submenu(submenu) => {
            let (items, owner) = (submenu.items.clone(), owner.clone());
            popup
                .submenu(
                    submenu.label.clone(),
                    window,
                    cx,
                    move |popup, window, cx| fill(popup, &items, &owner, window, cx),
                )
                .change_last(|item| {
                    let item = with_letter(item, &submenu.letter).disabled(submenu.disabled);
                    with_icon(item, submenu.drawing.as_deref())
                })
        }
        Entry::Services(_label) => popup,
    })
}

#[cfg(feature = "components")]
fn popup_item(item: &Item, owner: &Owner) -> PopupMenuItem {
    let mut shown = with_letter(PopupMenuItem::new(item.label.clone()), &item.letter)
        .checked(item.checked)
        .disabled(item.disabled);
    // An icon would hide the tick, which has the same place.
    if !item.checked {
        shown = with_icon(shown, item.drawing.as_deref());
    }
    if let Some(key) = keystroke(item) {
        shown = shown.shows_key(key);
    }
    let (item, owner) = (item.clone(), owner.clone());
    shown.on_click(move |click, window, cx| {
        let held = click_modifiers(&click.modifiers(), cx);
        let (item, owner) = (item.clone(), owner.clone());
        // Once the menu has closed and given the focus back: Paste is for the field that had it.
        window.defer(cx, move |window, cx| {
            window.defer(cx, move |window, cx| {
                // An open menu stays as it was. The window may have taken the item away since.
                let chosen = ChosenInMenu::of(&item);
                let root = owner.root.upgrade();
                if root.is_some_and(|root| chosen.find(&root.read(cx).menus()).is_some()) {
                    choose(&item, held, &owner, window, cx)
                }
            })
        });
    })
}

#[cfg(feature = "components")]
fn with_icon(item: PopupMenuItem, drawing: Option<&str>) -> PopupMenuItem {
    match crate::icon::of_control(drawing) {
        Some(icon) => item.icon(icon),
        None => item,
    }
}

#[cfg(feature = "components")]
fn with_letter(item: PopupMenuItem, letter: &Letter) -> PopupMenuItem {
    match letter {
        Some((at, letter)) => item.letter(*at, letter.clone()),
        None => item,
    }
}

#[cfg(feature = "components")]
fn keystroke(item: &Item) -> Option<gpui::Keystroke> {
    crate::input::keystroke(&gpui_keystrokes(item.key.as_deref()?)).ok()
}

/// The menu bar of macOS: the shortcuts GPUI knows of it, which keeps them when their items are gone, and
/// the items that can be chosen in it now.
#[derive(Default)]
struct InSystem {
    bound: HashSet<(String, Option<String>, Option<String>)>,
    choosable: Vec<ChosenInMenu>,
}

impl gpui::Global for InSystem {}

/// Whether the menu bar of macOS has this item now and it can be chosen. Else its key is for others.
pub(crate) fn choosable_in_system(chosen: &ChosenInMenu, cx: &gpui::App) -> bool {
    cx.try_global::<InSystem>()
        .is_some_and(|system| system.choosable.contains(chosen))
}

/// Shows `menus` in the system's menu bar.
pub(crate) fn show_in_system(menus: &[Menu], cx: &mut gpui::App) {
    let system = cx.default_global::<InSystem>();
    system.choosable = items(menus).map(ChosenInMenu::of).collect();
    // The disabled ones too: the system shows the key of an item only if there is a binding. Pressed, it
    // goes on to what else has a use for it (`choosable_in_system`).
    let new = menus
        .iter()
        .flat_map(|menu| all_items(&menu.items))
        .filter(|item| item.key.is_some())
        .filter(|item| {
            let id = (item.tag.clone(), item.key.clone(), item.does.clone());
            system.bound.insert(id)
        })
        .cloned()
        .collect::<Vec<_>>();
    // As with the menus of `Hob.Runtime`: a text field's own binding for the same keys wins.
    let context = cfg!(feature = "components")
        .then(|| Rc::new(gpui::KeyBindingContextPredicate::Identifier("Root".into())));
    let bindings = new
        .iter()
        .filter_map(|item| {
            let keys = gpui_keystrokes(item.key.as_deref()?);
            let action = Box::new(ChosenInMenu::of(item));
            gpui::KeyBinding::load(&keys, action, context.clone(), false, None, cx).ok()
        })
        .collect::<Vec<_>>();
    cx.bind_keys(bindings);
    let shown = menus
        .iter()
        .map(|menu| system_menu(&menu.label, false, &menu.items))
        .collect::<Vec<_>>();
    cx.set_menus(shown);
    #[cfg(target_os = "macos")]
    system_icons::show(menus);
}

/// What an entry is known by in the system's menu: whether it is a submenu, and its label.
#[cfg(any(target_os = "macos", test))]
fn known_by(entry: &Entry) -> Option<(bool, &str)> {
    match entry {
        Entry::Separator => None,
        Entry::Item(item) => Some((false, &item.label)),
        Entry::Submenu(submenu) => Some((true, &submenu.label)),
        Entry::Services(label) => Some((true, label)),
    }
}

/// Where each of `entries` stands in the system's menu, of which `system` has what its items are known
/// by, and nothing for one that isn't ours. AppKit puts items of its own into Window and Edit, so the
/// place alone doesn't tell. One that isn't found has no place, and so no icon.
#[cfg(any(target_os = "macos", test))]
fn places(entries: &[Entry], system: &[Option<(bool, String)>]) -> Vec<Option<usize>> {
    let mut from = 0;
    entries
        .iter()
        .map(|entry| {
            let known = known_by(entry)?;
            let at = system[from..].iter().position(|item| {
                item.as_ref()
                    .is_some_and(|(submenu, label)| (*submenu, label.as_str()) == known)
            })?;
            from += at + 1;
            Some(from - 1)
        })
        .collect()
}

/// The icons in the menu bar of macOS. GPUI, which has just made the system's menus, has no place for
/// them.
#[cfg(target_os = "macos")]
mod system_icons {
    use super::{places, Entry, Menu};
    use objc::runtime::{Object, Sel, BOOL, NO, YES};
    use objc::{class, msg_send, sel, sel_impl};
    use std::ffi::{c_char, CStr};

    const SIDE: f64 = 16.0;

    #[repr(C)]
    struct Size {
        width: f64,
        height: f64,
    }

    // SAFETY: as AppKit's NSSize, two doubles.
    unsafe impl objc::Encode for Size {
        fn encode() -> objc::Encoding {
            unsafe { objc::Encoding::from_str("{CGSize=dd}") }
        }
    }

    /// Does nothing if there is no bar, as in a test without an app.
    pub(super) fn show(menus: &[Menu]) {
        if !menus.iter().any(|menu| any_icon(&menu.items)) {
            return;
        }
        // SAFETY: AppKit is used on the main thread only, which is asked first. `msg_send!` makes a
        // reference of its receiver, so a message to nil is undefined: each object AppKit gives is an
        // `Option` here, and gets a message only if it is there. The menus hold their items, and
        // nothing changes them meanwhile.
        unsafe {
            let main: BOOL = msg_send![class!(NSThread), isMainThread];
            if main == NO {
                return;
            }
            let _shown = show_in_bar(menus);
        }
    }

    fn any_icon(entries: &[Entry]) -> bool {
        entries.iter().any(|entry| match entry {
            Entry::Item(item) => item.drawing.is_some(),
            Entry::Submenu(submenu) => submenu.drawing.is_some() || any_icon(&submenu.items),
            Entry::Separator | Entry::Services(_) => false,
        })
    }

    unsafe fn show_in_bar(menus: &[Menu]) -> Option<()> {
        let app: *mut Object = msg_send![class!(NSApplication), sharedApplication];
        let app = app.as_ref()?;
        let bar: *mut Object = msg_send![app, mainMenu];
        let titles = items_of(bar.as_ref()?);
        // GPUI gives its menus the delegate of the app, and AppKit its own doesn't.
        let delegate: *mut Object = msg_send![app, delegate];
        if delegate.is_null() || titles.len() != menus.len() {
            return None;
        }
        for (title, menu) in titles.into_iter().zip(menus) {
            if let Some(shown) = title.and_then(|title| submenu_of(title)) {
                show_in(shown, &menu.items, delegate);
            }
        }
        Some(())
    }

    unsafe fn show_in(menu: &Object, entries: &[Entry], delegate: *mut Object) {
        let items = items_of(menu);
        let known = items
            .iter()
            .map(|item| item.and_then(|item| known_by(item, delegate)))
            .collect::<Vec<_>>();
        for (entry, place) in entries.iter().zip(places(entries, &known)) {
            let Some(item) = place.and_then(|at| items[at]) else {
                continue;
            };
            let drawing = match entry {
                Entry::Item(item) => item.drawing.as_deref(),
                Entry::Submenu(submenu) => {
                    if let Some(inside) = submenu_of(item) {
                        show_in(inside, &submenu.items, delegate);
                    }
                    submenu.drawing.as_deref()
                }
                Entry::Separator | Entry::Services(_) => None,
            };
            if let Some(svg) = crate::icon::svg_of(drawing) {
                let _shown = set_image(item, svg.as_bytes());
            }
        }
    }

    unsafe fn items_of(menu: &Object) -> Vec<Option<&Object>> {
        let count: isize = msg_send![menu, numberOfItems];
        (0..count)
            .map(|at| {
                let item: *mut Object = msg_send![menu, itemAtIndex: at];
                item.as_ref()
            })
            .collect()
    }

    unsafe fn submenu_of(item: &Object) -> Option<&Object> {
        let submenu: *mut Object = msg_send![item, submenu];
        submenu.as_ref()
    }

    /// As `super::known_by`, for an item GPUI made. Nothing for one of AppKit's.
    unsafe fn known_by(item: &Object, delegate: *mut Object) -> Option<(bool, String)> {
        let submenu = submenu_of(item);
        let ours = match submenu {
            Some(submenu) => {
                let its: *mut Object = msg_send![submenu, delegate];
                its == delegate
            }
            None => {
                let action: Sel = msg_send![item, action];
                action == sel!(handleGPUIMenuItem:)
            }
        };
        if !ours {
            return None;
        }
        let title: *mut Object = msg_send![item, title];
        let text: *const c_char = msg_send![title.as_ref()?, UTF8String];
        if text.is_null() {
            return None;
        }
        let text = CStr::from_ptr(text).to_str().ok()?;
        Some((submenu.is_some(), text.to_owned()))
    }

    /// As a template the image has the colour of the text, also of a chosen or a disabled item.
    unsafe fn set_image(item: &Object, svg: &[u8]) -> Option<()> {
        let data: *mut Object =
            msg_send![class!(NSData), dataWithBytes: svg.as_ptr() length: svg.len()];
        let data = data.as_ref()?;
        let image: *mut Object = msg_send![class!(NSImage), alloc];
        let image: *mut Object = msg_send![image.as_ref()?, initWithData: data];
        let image = image.as_ref()?;
        let side = Size {
            width: SIDE,
            height: SIDE,
        };
        let _: () = msg_send![image, setSize: side];
        let _: () = msg_send![image, setTemplate: YES];
        let _: () = msg_send![item, setImage: image];
        let _: () = msg_send![image, release];
        Some(())
    }
}

fn system_menu(label: &str, disabled: bool, entries: &[Entry]) -> gpui::Menu {
    gpui::Menu {
        name: label.to_string().into(),
        disabled,
        items: entries
            .iter()
            .map(|entry| match entry {
                Entry::Separator => gpui::MenuItem::separator(),
                Entry::Services(label) => {
                    gpui::MenuItem::os_submenu(label.clone(), gpui::SystemMenuType::Services)
                }
                Entry::Submenu(submenu) => gpui::MenuItem::submenu(system_menu(
                    &submenu.label,
                    submenu.disabled,
                    &submenu.items,
                )),
                Entry::Item(item) => gpui::MenuItem::Action {
                    name: item.label.clone().into(),
                    action: Box::new(ChosenInMenu::of(item)),
                    os_action: None,
                    checked: item.checked,
                    disabled: item.disabled,
                },
            })
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(tag: &str, key: &str, does: Option<&str>, disabled: bool) -> Entry {
        Entry::Item(Item {
            label: tag.into(),
            letter: None,
            tag: tag.into(),
            key: Some(key.into()),
            checked: false,
            disabled,
            drawing: None,
            does: does.map(Into::into),
        })
    }

    fn menus() -> Vec<Menu> {
        let submenu = |disabled, tag: &str, key| {
            Entry::Submenu(Submenu {
                label: "More".into(),
                letter: None,
                disabled,
                drawing: None,
                items: vec![item(tag, key, Some("zoom"), false)],
            })
        };
        vec![Menu {
            label: "File".into(),
            letter: None,
            items: vec![
                item("quit", "primary-q", Some("quit"), false),
                item("save", "primary-s", None, false),
                Entry::Separator,
                item("close", "primary-w", Some("close_window"), true),
                submenu(false, "deep", "f3"),
                submenu(true, "off", "f4"),
            ],
        }]
    }

    #[test]
    fn an_entry_is_found_among_the_system_s_own_and_never_taken_for_one() {
        let entries = &menus()[0].items;
        let ours = |submenu, label: &str| Some((submenu, label.to_string()));
        let all = [
            ours(false, "quit"),
            ours(false, "save"),
            None,
            ours(false, "close"),
            ours(true, "More"),
            ours(true, "More"),
        ];
        let found = [Some(0), Some(1), None, Some(3), Some(4), Some(5)];
        assert_eq!(places(entries, &all), found);

        // The system's own before, between and after them.
        let mut mixed = vec![None, None];
        for item in all.clone() {
            mixed.extend([item, None]);
        }
        let moved = found.map(|at| at.map(|at| 2 + 2 * at));
        assert_eq!(places(entries, &mixed), moved);

        // One that is missing, renamed or of another kind has no place, and the rest keep theirs.
        for other in [None, ours(false, "Save"), ours(true, "save")] {
            let mut changed = all.clone();
            changed[1] = other;
            let mut left = found;
            left[1] = None;
            assert_eq!(places(entries, &changed), left);
        }
        assert_eq!(places(entries, &[]), [None; 6]);
    }

    #[test]
    fn a_key_finds_the_item_that_does_something_unless_it_is_off() {
        let found = |key: &str| {
            let key = crate::input::keystroke(key).unwrap();
            by_key(&menus(), &key).map(|item| item.tag)
        };
        assert_eq!(found("secondary-q").as_deref(), Some("quit"));
        assert_eq!(found("f3").as_deref(), Some("deep"));
        // One is a command of the window's, one is off itself, one in a menu that is.
        for key in ["secondary-s", "secondary-w", "f4", "q"] {
            assert_eq!(found(key), None, "{key}");
        }
    }

    #[gpui::test]
    fn the_system_s_bar_has_the_newest_menus(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            show_in_system(&menus(), cx);
            let bindings = |cx: &gpui::App| cx.key_bindings().borrow().bindings().count();
            let before = bindings(cx);
            // Also of the two that are off, for the system to show.
            assert_eq!(before, 5);
            show_in_system(&menus(), cx);
            assert_eq!(bindings(cx), before);
        });
        let quit = ChosenInMenu {
            tag: "quit".into(),
            key: Some("primary-q".into()),
            does: Some("quit".into()),
        };
        assert!(quit.quits() && quit.find(&menus()).is_some());
        // The shortcut an item had before, which GPUI still knows.
        let old = ChosenInMenu {
            key: Some("primary-x".into()),
            ..quit.clone()
        };
        assert_eq!(old.find(&menus()), None);
        let off = ChosenInMenu {
            tag: "close".into(),
            key: Some("primary-w".into()),
            does: Some("close_window".into()),
        };
        assert_eq!(off.find(&menus()), None);

        // Only the key of an item that can be chosen now is the menu's. The others go on.
        cx.update(|cx| {
            assert!(choosable_in_system(&quit, cx));
            assert!(!choosable_in_system(&old, cx) && !choosable_in_system(&off, cx));
            show_in_system(&[], cx);
            assert!(!choosable_in_system(&quit, cx));
        });
    }
}

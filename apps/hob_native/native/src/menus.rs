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

/// The shortcuts GPUI knows of the menu bar of macOS.
#[derive(Default)]
struct Bound(HashSet<(String, Option<String>, Option<String>)>);

impl gpui::Global for Bound {}

/// Shows `menus` in the system's menu bar.
pub(crate) fn show_in_system(menus: &[Menu], cx: &mut gpui::App) {
    let bound = cx.default_global::<Bound>();
    // The disabled ones too: the system shows the key of an item only if there is a binding. Pressed, it
    // does nothing (`ChosenInMenu::find`).
    let new = menus
        .iter()
        .flat_map(|menu| all_items(&menu.items))
        .filter(|item| item.key.is_some())
        .filter(|item| {
            let id = (item.tag.clone(), item.key.clone(), item.does.clone());
            bound.0.insert(id)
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

/// The icons in the menu bar of macOS. GPUI has no place for them, and has just made the system's menus,
/// entry for entry.
#[cfg(target_os = "macos")]
mod system_icons {
    use super::{Entry, Menu};
    use objc::runtime::{Object, BOOL, YES};
    use objc::{class, msg_send, sel, sel_impl};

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

    pub(super) fn show(menus: &[Menu]) {
        // SAFETY: on the main thread, where GPUI runs; every object is checked before it is used, and
        // messages to nil do nothing.
        unsafe {
            let app: *mut Object = msg_send![class!(NSApplication), sharedApplication];
            let bar: *mut Object = msg_send![app, mainMenu];
            for (at, menu) in menus.iter().enumerate() {
                let title = entry_at(bar, at);
                let menu_of: *mut Object = msg_send![title, submenu];
                show_in(menu_of, &menu.items);
            }
        }
    }

    unsafe fn show_in(menu: *mut Object, entries: &[Entry]) {
        for (at, entry) in entries.iter().enumerate() {
            let (drawing, inside) = match entry {
                Entry::Item(item) => (item.drawing.as_deref(), None),
                Entry::Submenu(submenu) => (submenu.drawing.as_deref(), Some(&submenu.items)),
                Entry::Separator | Entry::Services(_) => continue,
            };
            let shown = entry_at(menu, at);
            if let Some(svg) = crate::icon::svg_of(drawing) {
                set_image(shown, svg.as_bytes());
            }
            if let Some(items) = inside {
                let submenu: *mut Object = msg_send![shown, submenu];
                show_in(submenu, items);
            }
        }
    }

    /// Nothing, if the menu has fewer.
    unsafe fn entry_at(menu: *mut Object, at: usize) -> *mut Object {
        let count: isize = msg_send![menu, numberOfItems];
        if (at as isize) < count {
            msg_send![menu, itemAtIndex: at as isize]
        } else {
            std::ptr::null_mut()
        }
    }

    /// As a template the image has the colour of the text, also of a chosen or a disabled item.
    unsafe fn set_image(item: *mut Object, svg: &[u8]) {
        let data: *mut Object =
            msg_send![class!(NSData), dataWithBytes: svg.as_ptr() length: svg.len()];
        let image: *mut Object = msg_send![class!(NSImage), alloc];
        let image: *mut Object = msg_send![image, initWithData: data];
        if image.is_null() {
            return;
        }
        let side = Size {
            width: SIDE,
            height: SIDE,
        };
        let _: () = msg_send![image, setSize: side];
        let _: () = msg_send![image, setTemplate: YES as BOOL];
        let _: () = msg_send![item, setImage: image];
        let _: () = msg_send![image, release];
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
            ..quit
        };
        assert_eq!(old.find(&menus()), None);
        let off = ChosenInMenu {
            tag: "close".into(),
            key: Some("primary-w".into()),
            does: Some("close_window".into()),
        };
        assert_eq!(off.find(&menus()), None);
    }
}

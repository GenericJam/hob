//! HOB PATCH: tests of the `HOB PATCH` changes in this crate (`PATCHES.md`). A file of its
//! own, so a process of its own: the animation clock and the menu observer are the
//! process's.

use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    sync::{Mutex, MutexGuard},
    time::Duration,
};

use gpui::{
    AnyElement, App, AppContext as _, Bounds, Context, Entity, FocusHandle, Hsla,
    InteractiveElement as _, IntoElement, KeyUpEvent, Keystroke, ListAlignment, ListState,
    Modifiers, ParentElement as _, Pixels, Render, RenderOnce, Role, SharedString,
    StatefulInteractiveElement as _, Styled as _, TestAppContext, VisualTestContext, Window,
    accesskit,
    animation_clock::{self, CaretMode},
    div, point, px, size,
};
use gpui_component::{
    IndexPath, Root, Theme, WindowExt as _,
    button::Button,
    combobox::{Combobox, ComboboxState},
    dialog::Dialog,
    menu::{MenuPart, PopupMenu, PopupMenuItem, observe_menus},
    native_menu::{NativeMenu, set_drawn_menus},
    notification::Notification,
    radio::Radio,
    searchable_list::{SearchableListItem, SearchableVec},
    sidebar::{Sidebar, SidebarCollapsible, SidebarGroup, SidebarMenu, SidebarMenuItem},
    switch::Switch,
};

const MS: Duration = Duration::from_millis(1);

static CLOCK: Mutex<()> = Mutex::new(());

/// The clock for one test, running again when the test is over.
struct Clock(#[allow(dead_code)] MutexGuard<'static, ()>);

impl Clock {
    fn lock() -> Self {
        let guard = CLOCK
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        animation_clock::resume(CaretMode::Initial);
        Self(guard)
    }
}

impl Drop for Clock {
    fn drop(&mut self) {
        animation_clock::resume(CaretMode::Initial);
    }
}

type Draw = Rc<dyn Fn(&mut Window, &mut App) -> AnyElement>;

struct Page(Draw);

impl Render for Page {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div().size_full().child((self.0)(window, cx))
    }
}

fn page(
    cx: &mut TestAppContext,
    draw: impl Fn(&mut Window, &mut App) -> AnyElement + 'static,
) -> &mut VisualTestContext {
    cx.update(gpui_component::init);
    let (_, cx) = cx.add_window_view(|window, cx| {
        let page = cx.new(|_| Page(Rc::new(draw)));
        Root::new(page, window, cx)
    });
    cx.simulate_resize(size(px(800.), px(600.)));
    redraw(cx);
    cx
}

fn redraw(cx: &mut VisualTestContext) {
    // Twice, with what the first frame deferred run in between.
    for _ in 0..2 {
        cx.update(|window, cx| {
            window.refresh();
            window.draw(cx).clear(cx);
        });
        cx.run_until_parked();
    }
}

fn focused(handle: &FocusHandle, cx: &mut VisualTestContext) -> bool {
    cx.update(|window, _| handle.is_focused(window))
}

/// The accessibility tree the window sent last.
struct Tree(accesskit::TreeUpdate);

impl Tree {
    fn of(cx: &mut VisualTestContext) -> Self {
        assert!(cx.simulate_a11y_activation());
        redraw(cx);
        Self(cx.a11y_tree().expect("an accessibility tree"))
    }

    fn all(&self, role: Role) -> Vec<(accesskit::NodeId, &accesskit::Node)> {
        self.0
            .nodes
            .iter()
            .filter(|(_, node)| node.role() == role)
            .map(|(id, node)| (*id, node))
            .collect()
    }

    fn one(&self, role: Role) -> (accesskit::NodeId, &accesskit::Node) {
        let all = self.all(role);
        assert_eq!(all.len(), 1, "{role:?}: {:#?}", self.0.nodes);
        all[0]
    }

    fn holds(&self, ancestor: accesskit::NodeId, id: accesskit::NodeId) -> bool {
        ancestor == id
            || self
                .0
                .nodes
                .iter()
                .find(|(parent, _)| *parent == ancestor)
                .is_some_and(|(_, node)| node.children().iter().any(|child| self.holds(*child, id)))
    }
}

/// What hob draws in a dialog: content that holds the focus itself, and a button.
struct Content {
    body: FocusHandle,
    button: FocusHandle,
    close: FocusHandle,
    button_drawn: Cell<bool>,
}

impl Content {
    fn new(cx: &mut VisualTestContext) -> Rc<Self> {
        cx.update(|_, cx| {
            Rc::new(Self {
                body: cx.focus_handle(),
                button: cx.focus_handle(),
                close: cx.focus_handle(),
                button_drawn: Cell::new(true),
            })
        })
    }

    fn draw(&self) -> impl IntoElement {
        div()
            .id("content")
            .role(Role::Group)
            .track_focus(&self.body.clone().tab_stop(true))
            .debug_selector(|| "content".into())
            .h(px(60.))
            .children(self.button_drawn.get().then(|| {
                div()
                    .id("button")
                    .role(Role::Button)
                    .aria_label("Apply")
                    .track_focus(&self.button.clone().tab_stop(true))
                    .size(px(20.))
            }))
    }

    fn open(
        self: &Rc<Self>,
        cx: &mut VisualTestContext,
        style: impl Fn(Dialog) -> Dialog + 'static,
    ) {
        let content = self.clone();
        cx.update(|window, cx| {
            let body = content.body.clone();
            window.open_dialog(cx, move |dialog, _, _| {
                let observer = |name: &'static str| {
                    div()
                        .absolute()
                        .inset_0()
                        .debug_selector(move || name.into())
                        .into_any_element()
                };
                style(dialog)
                    .title("Rename the note".to_string())
                    .close_button_identity("rename-close", content.close.clone())
                    .observers(Some(observer("panel")), Some(observer("close-button")))
                    .body_focus(content.body.clone())
                    .child(content.draw())
            });
            window.defer(cx, move |window, cx| body.focus(window, cx));
        });
        redraw(cx);
    }
}

fn reduce_motion(cx: &mut VisualTestContext) {
    cx.update(|_, cx| cx.set_reduce_motion(true));
}

#[gpui::test]
fn an_open_dialog_is_one_named_node_with_the_focus_and_a_named_close_button_in_it(
    cx: &mut TestAppContext,
) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    reduce_motion(cx);
    let content = Content::new(cx);
    content.open(cx, |dialog| dialog);

    let tree = Tree::of(cx);
    let (dialog, node) = tree.one(Role::Dialog);
    assert_eq!(node.label(), Some("Rename the note"));
    assert!(node.is_modal());
    let (group, _) = tree.one(Role::Group);
    assert_eq!(tree.0.focus, group);
    assert!(tree.holds(dialog, group));

    let (close, node) = *tree
        .all(Role::Button)
        .iter()
        .find(|(_, node)| node.author_id() == Some("rename-close"))
        .expect("the close button");
    assert_eq!(node.label(), Some("Close"));
    assert!(tree.holds(dialog, close));

    cx.update(|window, cx| content.close.focus(window, cx));
    assert_eq!(Tree::of(cx).0.focus, close);
}

#[gpui::test]
fn the_dialogs_content_has_the_focus_for_the_dialog(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    reduce_motion(cx);
    let content = Content::new(cx);
    content.open(cx, |dialog| dialog);
    assert!(focused(&content.body, cx));

    // A press on the title, above the content.
    let title = {
        let panel = cx.debug_bounds("panel").expect("the panel");
        panel.origin + point(px(24.), px(20.))
    };
    cx.update(|window, cx| content.button.focus(window, cx));
    redraw(cx);
    assert!(focused(&content.button, cx));
    cx.simulate_click(title, Modifiers::default());
    redraw(cx);
    assert!(focused(&content.body, cx));

    // Nothing has the focus any more, whatever had it.
    for had in [&content.body, &content.button, &content.close] {
        cx.update(|window, cx| had.focus(window, cx));
        redraw(cx);
        cx.update(|window, cx| window.blur(cx));
        redraw(cx);
        assert!(focused(&content.body, cx));
    }
}

#[gpui::test]
fn a_closed_dialog_leaves_no_focus_in_it(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    for reduced in [true, false] {
        cx.update(|_, cx| cx.set_reduce_motion(reduced));
        let content = Content::new(cx);
        content.open(cx, |dialog| dialog);
        assert!(focused(&content.body, cx));
        cx.update(|window, cx| {
            window.close_dialog(cx);
            assert!(window.focused(cx).is_none(), "reduced motion: {reduced}");
        });
        redraw(cx);
        cx.update(|window, cx| assert!(window.focused(cx).is_none()));
    }
}

#[gpui::test]
fn closing_every_dialog_leaves_no_focus_in_them(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    for reduced in [true, false] {
        cx.update(|_, cx| cx.set_reduce_motion(reduced));
        let (below, above) = (Content::new(cx), Content::new(cx));
        below.open(cx, |dialog| dialog);
        above.open(cx, |dialog| dialog);
        assert!(focused(&above.body, cx));
        cx.update(|window, cx| {
            window.close_all_dialogs(cx);
            assert!(window.focused(cx).is_none(), "reduced motion: {reduced}");
        });
        redraw(cx);
        cx.update(|window, cx| assert!(window.focused(cx).is_none()));
    }
}

#[gpui::test]
fn a_confirmed_dialog_gives_the_focus_to_the_content_of_the_one_below(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    for button_drawn in [true, false] {
        let (below, above) = (Content::new(cx), Content::new(cx));
        below.open(cx, |dialog| dialog);
        cx.update(|window, cx| below.button.focus(window, cx));
        redraw(cx);
        above.open(cx, |dialog| dialog);
        assert!(focused(&above.body, cx));

        // Confirming can take away the button that opened the dialog.
        below.button_drawn.set(button_drawn);
        cx.update(|window, cx| {
            let confirm = gpui_component::dialog::Confirm { secondary: false };
            window.dispatch_action(Box::new(confirm), cx);
        });
        redraw(cx);
        cx.executor().advance_clock(300 * MS);
        redraw(cx);
        assert_eq!(focused(&below.button, cx), button_drawn);
        assert_eq!(focused(&below.body, cx), !button_drawn);
        cx.update(|window, cx| window.close_dialog(cx));
        redraw(cx);
    }
}

#[gpui::test]
fn a_dialog_closes_on_clock_time(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    let content = Content::new(cx);
    let drawn = |cx: &mut VisualTestContext| {
        redraw(cx);
        cx.debug_bounds("panel").is_some()
    };
    animation_clock::finish(CaretMode::Initial);
    content.open(cx, |dialog| dialog);
    animation_clock::pause(CaretMode::Initial);
    cx.update(|window, cx| window.close_dialog(cx));
    assert!(drawn(cx));
    cx.executor().advance_clock(Duration::from_secs(5));
    assert!(drawn(cx), "time stands still");
    animation_clock::advance(300 * MS, CaretMode::Initial);
    assert!(!drawn(cx));

    animation_clock::finish(CaretMode::Initial);
    content.open(cx, |dialog| dialog);
    assert!(drawn(cx));
    cx.update(|window, cx| window.close_dialog(cx));
    assert!(!drawn(cx), "a finished clock has closed it");
}

#[gpui::test]
fn a_confirmed_dialog_gives_the_focus_back_on_clock_time(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let trigger = Rc::new(RefCell::new(None));
    let cx = page(cx, {
        let trigger = trigger.clone();
        move |_, cx| {
            let focus = trigger
                .borrow_mut()
                .get_or_insert_with(|| cx.focus_handle())
                .clone();
            div()
                .id("trigger")
                .track_focus(&focus)
                .size(px(20.))
                .into_any_element()
        }
    });
    let trigger: FocusHandle = trigger.borrow().clone().expect("the handle");
    cx.update(|window, cx| trigger.focus(window, cx));
    let content = Content::new(cx);
    content.open(cx, |dialog| dialog);
    assert!(focused(&content.body, cx));

    animation_clock::pause(CaretMode::Initial);
    cx.update(|window, cx| {
        let confirm = gpui_component::dialog::Confirm { secondary: false };
        window.dispatch_action(Box::new(confirm), cx);
    });
    cx.executor().advance_clock(Duration::from_secs(5));
    redraw(cx);
    assert!(!focused(&trigger, cx), "time stands still");
    animation_clock::advance(300 * MS, CaretMode::Initial);
    redraw(cx);
    assert!(focused(&trigger, cx));
}

#[gpui::test]
fn a_dialogs_own_size_limits_count_inside_the_window(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    reduce_motion(cx);
    let panel = |window: (f32, f32), style: fn(Dialog) -> Dialog, cx: &mut VisualTestContext| {
        cx.simulate_resize(size(px(window.0), px(window.1)));
        let content = Content::new(cx);
        content.open(cx, move |dialog| style(dialog).centered());
        // The observer is inside the border.
        let inner: Bounds<Pixels> = cx.debug_bounds("panel").expect("the panel");
        let panel = inner.dilate(px(1.));
        cx.update(|window, cx| window.close_dialog(cx));
        redraw(cx);
        assert!(
            (panel.center().x.as_f32() - window.0 / 2.).abs() <= 1.,
            "{panel:?}"
        );
        assert!(
            (panel.center().y.as_f32() - window.1 / 2.).abs() <= 1.,
            "{panel:?}"
        );
        (panel.size.width.as_f32(), panel.size.height.as_f32())
    };

    assert_eq!(panel((800., 100.), |dialog| dialog, cx).1, 68.);
    assert_eq!(
        panel((800., 600.), |dialog| dialog.min_h(px(300.)), cx).1,
        300.
    );
    assert_eq!(
        panel((800., 200.), |dialog| dialog.min_h(px(300.)), cx).1,
        168.
    );
    assert_eq!(
        panel((800., 600.), |dialog| dialog.max_h(px(100.)), cx).1,
        100.
    );
    assert_eq!(
        panel((800., 600.), |dialog| dialog.min_w(px(600.)), cx).0,
        600.
    );
    assert_eq!(
        panel((500., 600.), |dialog| dialog.min_w(px(600.)), cx).0,
        468.
    );
}

thread_local! {
    static PARTS: RefCell<Vec<String>> = const { RefCell::new(Vec::new()) };
}

fn record_menu(_: u64, part: MenuPart, _: &mut Window, _: &mut App) -> Option<AnyElement> {
    let (name, selector) = match part {
        MenuPart::Menu => ("menu".to_string(), "menu".to_string()),
        MenuPart::Item {
            row,
            label,
            disabled,
            checked,
            selected: _,
            submenu,
        } => (
            format!("{row} {label} disabled={disabled} checked={checked} submenu={submenu}"),
            format!("row-{row}"),
        ),
    };
    PARTS.with_borrow_mut(|parts| {
        if !parts.contains(&name) {
            parts.push(name);
        }
    });
    let observer = div().absolute().inset_0().debug_selector(|| selector);
    Some(observer.into_any_element())
}

/// Records the text colour it is drawn in.
#[derive(IntoElement)]
struct Probe(Rc<Cell<Option<Hsla>>>);

impl RenderOnce for Probe {
    fn render(self, window: &mut Window, _: &mut App) -> impl IntoElement {
        self.0.set(Some(window.text_style().color));
        div().size(px(8.))
    }
}

fn popover_text(cx: &mut VisualTestContext) {
    cx.update(|_, cx| Theme::global_mut(cx).popover_foreground = gpui::green());
}

#[gpui::test]
fn menus_show_their_parts_and_draw_in_the_popovers_text_colour(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    observe_menus(record_menu);
    let menu: Rc<RefCell<Option<Entity<PopupMenu>>>> = Rc::default();
    let cx = page(cx, {
        let menu = menu.clone();
        move |_, _| div().children(menu.borrow().clone()).into_any_element()
    });
    popover_text(cx);
    let color = Rc::new(Cell::new(None));
    cx.update(|window, cx| {
        let color = color.clone();
        *menu.borrow_mut() = Some(PopupMenu::build(window, cx, move |menu, window, cx| {
            let more = PopupMenu::build(window, cx, |menu, _, _| menu);
            menu.item(PopupMenuItem::new("Open"))
                .separator()
                .item(PopupMenuItem::new("Wrap").checked(true).disabled(true))
                .item(PopupMenuItem::submenu("More", more))
                .item(PopupMenuItem::element(move |_, _| Probe(color.clone())))
        }));
    });
    PARTS.with_borrow_mut(Vec::clear);
    redraw(cx);

    assert_eq!(
        PARTS.with_borrow(Vec::clone),
        [
            "menu",
            "0 Open disabled=false checked=false submenu=false",
            "2 Wrap disabled=true checked=true submenu=false",
            "3 More disabled=false checked=false submenu=true",
        ]
    );
    let menu = cx.debug_bounds("menu").expect("the menu's observer");
    let row = cx.debug_bounds("row-0").expect("the item's observer");
    assert!(menu.contains(&row.center()) && row.size.height < menu.size.height);
    assert_eq!(color.get(), Some(gpui::green()));
}

#[gpui::test]
fn drawn_menus_are_drawn_in_the_window(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    set_drawn_menus(true);
    cx.update(|window, cx| {
        NativeMenu::new()
            .menu("Copy", Box::new(gpui_component::input::Copy))
            .show(point(px(10.), px(10.)), window, cx);
    });
    cx.run_until_parked();
    let tree = Tree::of(cx);
    tree.one(Role::Menu);
    set_drawn_menus(false);
}

#[derive(Clone)]
struct Choice {
    title: &'static str,
    color: Rc<Cell<Option<Hsla>>>,
}

impl SearchableListItem for Choice {
    type Value = &'static str;

    fn title(&self) -> SharedString {
        self.title.into()
    }

    fn render(&self, _: &mut Window, _: &mut App) -> impl IntoElement {
        Probe(self.color.clone())
    }

    fn value(&self) -> &Self::Value {
        &self.title
    }

    fn disabled(&self) -> bool {
        self.title == "Pear"
    }
}

#[gpui::test]
fn options_draw_in_the_popovers_text_colour_and_a_disabled_one_says_so(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let state: Rc<RefCell<Option<Entity<ComboboxState<SearchableVec<Choice>>>>>> = Rc::default();
    let cx = page(cx, {
        let state = state.clone();
        move |_, _| {
            let state = state.borrow().clone();
            div()
                .w(px(200.))
                .children(state.map(|state| Combobox::new(&state)))
                .into_any_element()
        }
    });
    popover_text(cx);
    let colors = [(); 3].map(|_| Rc::new(Cell::new(None)));
    let items: Vec<_> = ["Apple", "Pear", "Plum"]
        .into_iter()
        .zip(colors.clone())
        .map(|(title, color)| Choice { title, color })
        .collect();
    cx.update(|window, cx| {
        *state.borrow_mut() = Some(cx.new(|cx| {
            ComboboxState::new(
                SearchableVec::new(items),
                Vec::<IndexPath>::new(),
                window,
                cx,
            )
            .searchable(true)
        }));
    });
    redraw(cx);
    cx.simulate_click(point(px(50.), px(10.)), Modifiers::default());
    redraw(cx);

    let tree = Tree::of(cx);
    let rows: Vec<_> = tree
        .all(Role::ListItem)
        .iter()
        .map(|(_, node)| (node.label(), node.is_disabled()))
        .collect();
    assert_eq!(
        rows,
        [
            (Some("Apple"), false),
            (Some("Pear"), true),
            (Some("Plum"), false)
        ]
    );
    // The last one: neither highlighted nor disabled.
    assert_eq!(colors[2].get(), Some(gpui::green()));
}

#[gpui::test]
fn a_radio_tracks_the_focus_handle_of_its_group(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let handle = Rc::new(RefCell::new(None));
    let clicked = Rc::new(Cell::new(false));
    let cx = page(cx, {
        let (handle, clicked) = (handle.clone(), clicked.clone());
        move |_, cx| {
            let focus = handle
                .borrow_mut()
                .get_or_insert_with(|| cx.focus_handle())
                .clone();
            let clicked = clicked.clone();
            Radio::new("radio")
                .label("Weekly")
                .focus_handle(focus)
                .on_click(move |_, _, _| clicked.set(true))
                .into_any_element()
        }
    });
    let handle: FocusHandle = handle.borrow().clone().expect("the handle");
    cx.update(|window, cx| handle.focus(window, cx));
    let tree = Tree::of(cx);
    assert_eq!(tree.0.focus, tree.one(Role::RadioButton).0);
    cx.simulate_keystrokes("space");
    cx.simulate_event(KeyUpEvent {
        keystroke: Keystroke::parse("space").expect("a key"),
    });
    assert!(clicked.get());
}

#[gpui::test]
fn a_switch_is_one_tab_stop_with_the_handle_the_app_keeps(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let clicked = Rc::new(Cell::new(false));
    let handles = cx.update(|cx| [(); 3].map(|_| cx.focus_handle().tab_stop(true)));
    let cx = page(cx, {
        let (handles, clicked) = (handles.clone(), clicked.clone());
        move |_, _| {
            let [before, switch, after] = &handles;
            let clicked = clicked.clone();
            let stop = |id: &'static str, focus: &FocusHandle| {
                div().id(id).track_focus(focus).size(px(20.))
            };
            div()
                .child(stop("before", before))
                .child(
                    Switch::new("switch")
                        .accessibility_label("Alerts")
                        .track_focus(switch)
                        .on_click(move |_, _, _| clicked.set(true)),
                )
                .child(stop("after", after))
                .into_any_element()
        }
    });
    let [before, switch, after] = &handles;
    cx.update(|window, cx| before.focus(window, cx));
    redraw(cx);
    cx.update(|window, cx| window.focus_next(cx));
    assert!(focused(switch, cx));
    let tree = Tree::of(cx);
    assert_eq!(tree.0.focus, tree.one(Role::Switch).0);
    cx.simulate_keystrokes("space");
    cx.simulate_event(KeyUpEvent {
        keystroke: Keystroke::parse("space").expect("a key"),
    });
    assert!(clicked.get());
    cx.update(|window, cx| window.focus_next(cx));
    assert!(focused(after, cx));
}

#[gpui::test]
fn a_sidebar_uses_the_callers_list_state_and_hides_on_clock_time(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let list = ListState::new(0, ListAlignment::Top, px(100.));
    let collapsed = Rc::new(Cell::new(false));
    let cx = page(cx, {
        let (list, collapsed) = (list.clone(), collapsed.clone());
        move |_, _| {
            let underlay = div()
                .absolute()
                .inset_0()
                .debug_selector(|| "underlay".into());
            Sidebar::new("sidebar")
                .collapsible(SidebarCollapsible::Offcanvas)
                .collapsed(collapsed.get())
                .list_state(list.clone())
                .underlay(underlay)
                .children((0..40).map(|group| {
                    SidebarGroup::new(format!("Group {group}"))
                        .child(SidebarMenu::new().child(SidebarMenuItem::new("Item")))
                }))
                .into_any_element()
        }
    });
    let drawn = |cx: &mut VisualTestContext| {
        redraw(cx);
        cx.debug_bounds("underlay").is_some()
    };
    assert!(drawn(cx));
    assert_eq!(list.item_count(), 40);
    assert!(list.max_offset_for_scrollbar().y > px(0.));

    animation_clock::pause(CaretMode::Initial);
    collapsed.set(true);
    assert!(drawn(cx));
    cx.executor().advance_clock(Duration::from_secs(5));
    assert!(drawn(cx), "time stands still");
    animation_clock::finish(CaretMode::Initial);
    cx.run_until_parked();
    assert!(!drawn(cx));
}

#[gpui::test]
fn notifications_live_on_clock_time(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, |_, _| div().into_any_element());
    let count = |cx: &mut VisualTestContext| {
        cx.executor().advance_clock(100 * MS);
        cx.run_until_parked();
        cx.update(|window, cx| window.notifications(cx).len())
    };
    animation_clock::pause(CaretMode::Initial);
    cx.update(|window, cx| window.push_notification(Notification::new().message("Saved"), cx));
    cx.executor().advance_clock(Duration::from_secs(60));
    assert_eq!(count(cx), 1, "the 5 s it stays stand still");
    // Drawn in, timed out, drawn out: a tick of the clock for each.
    for _ in 0..3 {
        assert_eq!(count(cx), 1);
        animation_clock::advance(Duration::from_secs(6), CaretMode::Initial);
    }
    assert_eq!(count(cx), 0);

    // A finished clock ends the way in and out, and holds the time in between.
    cx.update(|window, cx| window.push_notification(Notification::new().message("Saved"), cx));
    animation_clock::finish(CaretMode::Initial);
    cx.executor().advance_clock(Duration::from_secs(60));
    assert_eq!(count(cx), 1);
    cx.update(|window, cx| window.clear_notifications(cx));
    assert_eq!(count(cx), 0);
}

#[gpui::test]
fn a_buttons_observer_covers_it_and_an_icon_button_stays_one(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let cx = page(cx, move |_, _| {
        let button = |id: &'static str| {
            Button::new(id)
                .icon(gpui_component::IconName::Close)
                .debug_selector(move || id.into())
        };
        let observer = div()
            .absolute()
            .inset_0()
            .debug_selector(|| "observer".into());
        div()
            .flex()
            .child(button("plain"))
            .child(button("observed").relative().observer(observer))
            .into_any_element()
    });
    let plain = cx.debug_bounds("plain").expect("the button");
    let observed = cx.debug_bounds("observed").expect("the observed button");
    let observer = cx.debug_bounds("observer").expect("the observer");
    assert_eq!(observed.size, plain.size);
    assert_eq!(observer.dilate(px(1.)), observed, "all inside its border");
}

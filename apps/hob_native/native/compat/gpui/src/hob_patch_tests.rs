//! HOB PATCH: tests of the patches in `app.rs`, `window.rs`, `elements/div.rs` and the test
//! window (see PATCHES.md).

use crate::{
    AppContext as _, Bounds, Context, Empty, FocusHandle, Hitbox, HitboxBehavior,
    InteractiveElement as _, IntoElement, Keystroke, Modifiers, MouseButton, ParentElement as _,
    Pixels, Render, Role, StatefulInteractiveElement as _, Styled as _, TestAppContext, Window,
    WindowAppearance, canvas, div, fill, point, px, red, rgb, size,
};
use std::{cell::RefCell, rc::Rc};

#[gpui::test]
fn a_repeated_key_down_is_held(cx: &mut TestAppContext) {
    let seen = Rc::new(RefCell::new(Vec::new()));
    let _subscriptions = cx.update(|cx| {
        let (observed, intercepted) = (seen.clone(), seen.clone());
        [
            cx.intercept_keystrokes(move |event, _, _| {
                intercepted
                    .borrow_mut()
                    .push(("intercepted", event.is_held))
            }),
            cx.observe_keystrokes(move |event, _, _| {
                observed.borrow_mut().push(("observed", event.is_held))
            }),
        ]
    });
    let (_, cx) = cx.add_window_view(|_, _| Empty);
    cx.update(|window, cx| {
        let key = Keystroke::parse("ctrl-k").unwrap();
        window.dispatch_keystroke(key.clone(), cx);
        window.dispatch_key_down(key, true, cx);
    });
    assert_eq!(
        *seen.borrow(),
        [
            ("intercepted", false),
            ("observed", false),
            ("intercepted", true),
            ("observed", true)
        ]
    );
}

#[gpui::test]
fn a_simulated_appearance_replaces_the_systems(cx: &mut TestAppContext) {
    let (_, cx) = cx.add_window_view(|_, _| Empty);
    let changes = Rc::new(RefCell::new(Vec::new()));
    let _subscription = cx.update(|window, _| {
        let changes = changes.clone();
        window.observe_window_appearance(move |window, cx| {
            changes
                .borrow_mut()
                .push((window.appearance(), cx.window_appearance()))
        })
    });
    let system = cx.update(|window, _| window.appearance());
    let dark = WindowAppearance::Dark;
    assert_ne!(system, dark);

    cx.cx.update(|cx| cx.simulate_window_appearance(Some(dark)));
    assert_eq!(*changes.borrow(), [(dark, dark)]);
    let opened_meanwhile = cx.cx.add_window(|_, _| Empty);
    let appearance = opened_meanwhile.update(&mut cx.cx, |_, window, _| window.appearance());
    assert_eq!(appearance.unwrap(), dark);

    cx.cx.update(|cx| cx.simulate_window_appearance(None));
    assert_eq!(changes.borrow().last().unwrap().0, system);
}

/// Content of two hitboxes in an outer one, with a bar over its right half.
struct Covered {
    hitboxes: Rc<RefCell<Vec<Hitbox>>>,
}

impl Render for Covered {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let hitboxes = self.hitboxes.clone();
        canvas(
            move |bounds, window, _| {
                let right = Bounds::new(
                    point(bounds.center().x, bounds.top()),
                    size(bounds.size.width / 2., bounds.size.height),
                );
                let outer = window.insert_hitbox(bounds, HitboxBehavior::Normal);
                let first = window.insert_hitbox_mark();
                let content = window.insert_hitbox(bounds, HitboxBehavior::Normal);
                let last = window.insert_hitbox_mark();
                let bar = window.insert_hitbox(right, HitboxBehavior::Cover { first, last });
                *hitboxes.borrow_mut() = vec![outer, content, bar];
            },
            |_, _, _, _| {},
        )
        .size_full()
    }
}

#[gpui::test]
fn a_cover_takes_the_pointer_from_what_is_between_its_marks(cx: &mut TestAppContext) {
    let hitboxes = Rc::new(RefCell::new(Vec::new()));
    let (_, cx) = cx.add_window_view(|_, _| Covered {
        hitboxes: hitboxes.clone(),
    });
    let mut hovered = |x: f32| {
        let position = cx.update(|window, _| {
            let viewport = window.viewport_size();
            point(viewport.width * x, viewport.height / 2.)
        });
        cx.simulate_mouse_move(position, None, Modifiers::default());
        cx.update(|window, _| {
            let hitboxes = hitboxes.borrow();
            let states: [_; 3] = std::array::from_fn(|index| {
                let hitbox: &Hitbox = &hitboxes[index];
                assert_eq!(
                    hitbox.is_hovered(window),
                    hitbox.is_hovered_at(position, window)
                );
                (
                    hitbox.is_hovered(window),
                    hitbox.should_handle_scroll(window),
                )
            });
            states
        })
    };
    // Outer, content, bar: hovered, scrolls.
    assert_eq!(hovered(0.25), [(true, true), (true, true), (false, false)]);
    assert_eq!(hovered(0.75), [(true, true), (false, true), (true, true)]);
}

/// A box that is red while pressed, with no other listener, and a group whose hidden child
/// shows while the group is pressed.
struct Pressed;

impl Render for Pressed {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .size_full()
            .child(
                div()
                    .id("box")
                    .size(px(20.))
                    .bg(rgb(0x0000ff))
                    .active(|style| style.bg(red())),
            )
            .child(
                div().id("group").group("group").size(px(20.)).child(
                    div()
                        .id("shown")
                        .size(px(5.))
                        .bg(rgb(0x00ff00))
                        .invisible()
                        .group_active("group", |style| style.visible()),
                ),
            )
    }
}

#[gpui::test]
fn pressed_styles_apply_without_other_listeners_and_to_hidden_elements(cx: &mut TestAppContext) {
    let (_, cx) = cx.add_window_view(|_, _| Pressed);
    let painted = |cx: &mut crate::VisualTestContext| {
        cx.run_until_parked();
        cx.update(|window, _| {
            let paints = |color: crate::Hsla| {
                let color = crate::Background::from(color);
                window
                    .painted_quads()
                    .iter()
                    .any(|quad| quad.background == color)
            };
            (paints(red()), paints(rgb(0x00ff00).into()))
        })
    };
    let at = |y: f32| point(px(10.), px(y));
    assert_eq!(painted(cx), (false, false));

    cx.simulate_mouse_down(at(10.), MouseButton::Left, Modifiers::default());
    assert_eq!(painted(cx), (true, false));
    cx.simulate_mouse_up(at(10.), MouseButton::Left, Modifiers::default());
    assert_eq!(painted(cx), (false, false));

    cx.simulate_mouse_down(at(30.), MouseButton::Left, Modifiers::default());
    assert_eq!(painted(cx), (false, true));
    cx.simulate_mouse_up(at(30.), MouseButton::Left, Modifiers::default());
    assert_eq!(painted(cx), (false, false));
}

/// A button that counts the actions a screen reader asks of it.
struct Accessible {
    focus: FocusHandle,
    focused: Rc<RefCell<usize>>,
}

impl Render for Accessible {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let focused = self.focused.clone();
        div()
            .id("button")
            .role(Role::Button)
            .track_focus(&self.focus)
            .size_full()
            .on_a11y_action(accesskit::Action::Focus, move |_, _, _| {
                *focused.borrow_mut() += 1;
            })
    }
}

#[gpui::test]
fn a_test_window_is_read_and_driven_as_by_a_screen_reader(cx: &mut TestAppContext) {
    let focused = Rc::new(RefCell::new(0));
    let (_, cx) = cx.add_window_view(|_, cx| Accessible {
        focus: cx.focus_handle(),
        focused: focused.clone(),
    });
    assert!(cx.a11y_tree().is_none());
    assert!(cx.simulate_a11y_activation());

    let tree = cx.a11y_tree().expect("the window's accessibility tree");
    let (button, _) = tree
        .nodes
        .iter()
        .find(|(_, node)| node.role() == Role::Button)
        .expect("the button's node");
    assert!(cx.simulate_a11y_action(accesskit::ActionRequest {
        action: accesskit::Action::Focus,
        target_tree: accesskit::TreeId::ROOT,
        target_node: *button,
        data: None,
    }));
    assert_eq!(*focused.borrow(), 1);
}

/// A frame rounded `radius`, hiding its overflow, around a cached view filling it.
struct Frame {
    radius: Pixels,
    filled: crate::Entity<Filled>,
}

struct Filled;

impl Render for Filled {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        canvas(
            |_, _, _| {},
            |bounds, _, window, _| window.paint_quad(fill(bounds, red())),
        )
        .size_full()
    }
}

impl Render for Frame {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .size(px(100.))
            .rounded(self.radius)
            .overflow_hidden()
            .child(
                self.filled
                    .clone()
                    .cached(crate::StyleRefinement::default().size_full()),
            )
    }
}

#[gpui::test]
fn a_cached_view_follows_the_rounded_clip_around_it(cx: &mut TestAppContext) {
    let (frame, cx) = cx.add_window_view(|_, cx| Frame {
        radius: px(20.),
        filled: cx.new(|_| Filled),
    });
    for radius in [px(20.), px(0.), px(30.)] {
        frame.update(cx, |frame, cx| {
            frame.radius = radius;
            cx.notify();
        });
        cx.run_until_parked();
        cx.update(|window, _| {
            let scale = window.scale_factor();
            let radii: Vec<_> = window
                .rendered_scene()
                .quads
                .iter()
                .map(|quad| quad.corner_radii.top_left.0 / scale)
                .collect();
            // A rounded quad is drawn as its inside, a rectangle, and what is around it.
            let largest = radii.iter().copied().fold(0., f32::max);
            assert_eq!(px(largest), radius, "{radii:?}");
        });
    }
}

/// 100 by 100 with a border of 2, and a child laid over it as hob's are.
struct Framed {
    handle: crate::ScrollHandle,
    padding: Pixels,
    content: Vec<Pixels>,
}

impl Render for Framed {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let laid_over = (!self.content.is_empty()).then(|| div().absolute().inset_0());
        div()
            .id("framed")
            .size(px(100.))
            .border_2()
            .p(self.padding)
            .overflow_y_scroll()
            .track_scroll(&self.handle)
            .children(self.content.iter().map(|height| div().h(*height)))
            .children(laid_over)
    }
}

#[gpui::test]
fn a_div_scrolls_as_far_as_its_content_is_out_of_view(cx: &mut TestAppContext) {
    for (padding, content, max) in [
        (5., vec![], 0.),
        (5., vec![60.], 0.),
        (5., vec![86.], 0.),
        (5., vec![200.], 114.),
        // As large as the view itself, and content all the same.
        (0., vec![96., 96., 96.], 192.),
    ] {
        let handle = crate::ScrollHandle::new();
        let framed = Framed {
            handle: handle.clone(),
            padding: px(padding),
            content: content.iter().copied().map(px).collect(),
        };
        let (_, cx) = cx.add_window_view(|_, _| framed);
        cx.update(|window, cx| window.draw(cx).clear(cx));
        assert_eq!(handle.max_offset().y, px(max), "{padding} {content:?}");
        let inside = Bounds::new(point(px(2.), px(2.)), size(px(96.), px(96.)));
        assert_eq!(handle.inside(), inside);
    }
}

/// 100 by 100 with an uneven border (top 10, bottom 4, left 8, right 6) and 5 items of 30px.
struct BorderedList {
    handle: crate::ScrollHandle,
    horizontal: bool,
    border_top: Pixels,
    border_bottom: Pixels,
}

impl BorderedList {
    fn new(handle: crate::ScrollHandle, horizontal: bool) -> Self {
        Self {
            handle,
            horizontal,
            border_top: px(10.),
            border_bottom: px(4.),
        }
    }
}

impl Render for BorderedList {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let mut container = div()
            .id("bordered-list")
            .size(px(100.))
            .border_t(self.border_top)
            .border_b(self.border_bottom)
            .border_l(px(8.))
            .border_r(px(6.))
            .track_scroll(&self.handle);
        if self.horizontal {
            container = container
                .overflow_x_scroll()
                .flex()
                .flex_row()
                .children((0..5).map(|_| div().w(px(30.)).h_full().flex_shrink_0()));
        } else {
            container = container
                .overflow_y_scroll()
                .children((0..5).map(|_| div().h(px(30.))));
        }
        container
    }
}

#[gpui::test]
fn scroll_to_item_stays_inside_the_border(cx: &mut TestAppContext) {
    // Vertical: inside is y=10..96 (height 86); items are 10..40, 40..70, 70..100, 100..130, 130..160.
    let handle = crate::ScrollHandle::new();
    let (_, cx) = cx.add_window_view(|_, _| BorderedList::new(handle.clone(), false));
    cx.update(|window, cx| window.draw(cx).clear(cx));

    // Item 2 ends at 100, behind the 4px bottom border (96..100), so scrolling to it moves by -4.
    handle.scroll_to_item(2);
    cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(handle.offset().y, px(-4.));

    // Item 3 below: flush with inside bottom (96 - 130 = -34).
    handle.scroll_to_item(3);
    cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(handle.offset().y, px(-34.));

    // Item 0 above: flush with inside top (10 - 10 = 0).
    handle.scroll_to_item(0);
    cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(handle.offset().y, px(0.));

    // Horizontal: inside is x=8..94 (width 86); items are 8..38, 38..68, 68..98, 98..128, 128..158.
    let h_handle = crate::ScrollHandle::new();
    let (_, h_cx) = cx.add_window_view(|_, _| BorderedList::new(h_handle.clone(), true));
    h_cx.update(|window, cx| window.draw(cx).clear(cx));

    h_handle.scroll_to_item(2);
    h_cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(h_handle.offset().x, px(-4.));

    h_handle.scroll_to_item(3);
    h_cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(h_handle.offset().x, px(-34.));

    h_handle.scroll_to_item(0);
    h_cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(h_handle.offset().x, px(0.));
}

#[gpui::test]
fn scroll_to_top_of_item_stays_inside_the_border(cx: &mut TestAppContext) {
    let handle = crate::ScrollHandle::new();
    let (_, cx) = cx.add_window_view(|_, _| BorderedList::new(handle.clone(), false));
    cx.update(|window, cx| window.draw(cx).clear(cx));

    // Item 1 to top of inside (10 - 40 = -30).
    handle.scroll_to_top_of_item(1);
    cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(handle.offset().y, px(-30.));
}

#[gpui::test]
fn top_and_bottom_item_stay_inside_the_border(cx: &mut TestAppContext) {
    let handle = crate::ScrollHandle::new();
    let (_, cx) = cx.add_window_view(|_, _| BorderedList::new(handle.clone(), false));
    cx.update(|window, cx| window.draw(cx).clear(cx));

    // At -35, inside top is at 45 (item 1); outer top at 35 would be item 0.
    handle.set_offset(point(px(0.), px(-35.)));
    assert_eq!(handle.top_item(), 1);

    // At -2, inside bottom is at 98 (item 2); outer bottom at 102 would be item 3.
    handle.set_offset(point(px(0.), px(-2.)));
    assert_eq!(handle.bottom_item(), 2);
}

#[gpui::test]
fn scroll_to_item_before_first_draw_and_on_border_change_uses_current_border(
    cx: &mut TestAppContext,
) {
    let handle = crate::ScrollHandle::new();
    handle.scroll_to_item(2);
    let (_, view_cx) = cx.add_window_view(|_, _| BorderedList::new(handle.clone(), false));
    view_cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(handle.offset().y, px(-4.));

    let top_handle = crate::ScrollHandle::new();
    top_handle.scroll_to_top_of_item(1);
    let (view, top_cx) = cx.add_window_view(|_, _| BorderedList::new(top_handle.clone(), false));
    top_cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(top_handle.offset().y, px(-30.));

    // Growing the bottom border from 4 to 14 leaves inside bottom at 86; item 2 ends at 100.
    view.update(top_cx, |list, cx| {
        list.border_bottom = px(14.);
        cx.notify();
    });
    top_handle.set_offset(point(px(0.), px(0.)));
    top_handle.scroll_to_item(2);
    top_cx.update(|window, cx| window.draw(cx).clear(cx));
    assert_eq!(top_handle.offset().y, px(-14.));
}

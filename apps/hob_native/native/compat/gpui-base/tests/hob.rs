//! HOB PATCH: tests of the `HOB PATCH` changes in this crate (`PATCHES.md`). A file of its
//! own, so a process of its own: the animation clock is the process's.

use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    sync::{Mutex, MutexGuard},
    time::{Duration, Instant},
};

use gpui::{
    AppContext as _, Context, Entity, InteractiveElement as _, IntoElement, ParentElement as _,
    Render, ScrollEvent, ScrollHandle, StatefulInteractiveElement as _, Styled as _,
    TestAppContext, VisualTestContext, Window, accesskit,
    animation_clock::{self, CaretMode},
    div, point, px,
};
use gpui_base::{
    Scrollbar, ScrollbarMode, ScrollbarStyles, ScrollbarTheme, Theme, ToastManager, ToastMotion,
    ToastOptions,
    input::{InputAccessibility, InputState},
    motion::{Presence, PresencePhase, Spring, Transition, spring, transition},
};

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

const MS: Duration = Duration::from_millis(1);

fn draw(cx: &mut VisualTestContext) {
    cx.update(|window, cx| {
        window.refresh();
        window.draw(cx).clear(cx);
    });
}

fn frames_requested(cx: &mut VisualTestContext) -> usize {
    cx.update(|window, cx| window.simulate_next_frame(cx))
}

#[derive(Clone, Copy, Debug)]
struct Sample {
    transition: f32,
    spring: f32,
    presence: PresencePhase,
}

struct Moving {
    target: Rc<Cell<f32>>,
    seen: Rc<Cell<Option<Sample>>>,
}

impl Render for Moving {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let target = self.target.get();
        let policy = Transition::new(100 * MS).ease(|progress| progress);
        self.seen.set(Some(Sample {
            transition: transition("transition", target, policy.clone(), window, cx),
            spring: spring("spring", target, Spring::new(100 * MS), window, cx),
            presence: Presence::new("presence", target > 0.)
                .transition(policy)
                .sample(window, cx)
                .phase,
        }));
        div()
    }
}

#[gpui::test]
fn motion_stands_still_moves_and_ends_with_the_clock(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let target = Rc::new(Cell::new(0.));
    let seen = Rc::new(Cell::new(None));
    let (_, cx) = cx.add_window_view({
        let (target, seen) = (target.clone(), seen.clone());
        move |_, _| Moving { target, seen }
    });
    let sample = |cx: &mut VisualTestContext| {
        draw(cx);
        seen.get().expect("the view was drawn")
    };
    sample(cx);
    frames_requested(cx);

    animation_clock::pause(CaretMode::Initial);
    target.set(1.);
    let start = sample(cx);
    assert_eq!((start.transition, start.spring), (0., 0.));
    assert_eq!(start.presence, PresencePhase::Entering);
    assert_eq!(frames_requested(cx), 0, "time stands still");

    animation_clock::advance(50 * MS, CaretMode::Initial);
    let halfway = sample(cx);
    assert!((halfway.transition - 0.5).abs() < 0.001, "{halfway:?}");
    assert!(halfway.spring > 0. && halfway.spring < 1., "{halfway:?}");

    animation_clock::finish(CaretMode::Initial);
    let end = sample(cx);
    assert_eq!((end.transition, end.spring), (1., 1.));
    assert_eq!(end.presence, PresencePhase::Present);

    // What starts while finished is at its end at once, and stays there afterwards.
    target.set(0.);
    let end = sample(cx);
    assert_eq!((end.transition, end.spring), (0., 0.));
    assert_eq!(end.presence, PresencePhase::Absent);
    assert_eq!(frames_requested(cx), 0);
    animation_clock::resume(CaretMode::Initial);
    let end = sample(cx);
    assert_eq!((end.transition, end.spring), (0., 0.));

    target.set(1.);
    sample(cx);
    assert!(frames_requested(cx) > 0, "a running clock animates");
}

struct Scrolling(ScrollHandle);

impl Render for Scrolling {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .relative()
            .size(px(100.))
            .child(
                div()
                    .id("area")
                    .size_full()
                    .overflow_y_scroll()
                    .track_scroll(&self.0)
                    .child(div().h(px(500.)).w_full()),
            )
            .child(Scrollbar::vertical(&self.0).mode(ScrollbarMode::Scrolling))
    }
}

#[gpui::test]
fn the_scrollbar_hides_on_clock_time(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    cx.update(|cx| {
        gpui_base::init(cx);
        let styles = ScrollbarStyles::default().thumb(|thumb| thumb.bg(gpui::red()));
        Theme::global_mut(cx).scrollbar = ScrollbarTheme::new().with_styles(styles);
    });
    let handle = ScrollHandle::new();
    let (_, cx) = cx.add_window_view({
        let handle = handle.clone();
        move |_, _| Scrolling(handle)
    });
    let shown = |cx: &mut VisualTestContext| {
        draw(cx);
        cx.update(|window, _| {
            window
                .painted_quads()
                .iter()
                .any(|quad| !quad.background.is_transparent())
        })
    };
    let scroll = |to: f32, cx: &mut VisualTestContext| {
        // A frame between the event and the new offset would take it for no scroll.
        cx.run_until_parked();
        cx.simulate_event(ScrollEvent {
            position: point(px(50.), px(50.)),
            ..Default::default()
        });
        handle.set_offset(point(px(0.), px(to)));
    };
    assert!(!shown(cx));

    animation_clock::pause(CaretMode::Initial);
    scroll(-40., cx);
    assert!(shown(cx));
    // The 2 s it stays are the clock's: real (here the executor's) time doesn't count.
    cx.executor().advance_clock(Duration::from_secs(10));
    assert!(shown(cx));
    animation_clock::advance(Duration::from_secs(1), CaretMode::Initial);
    assert!(shown(cx));
    animation_clock::advance(Duration::from_secs(2), CaretMode::Initial);
    assert!(!shown(cx));

    scroll(-80., cx);
    assert!(shown(cx));
    animation_clock::finish(CaretMode::Initial);
    assert!(!shown(cx), "a finished clock shows the idle appearance");
    scroll(-120., cx);
    assert!(!shown(cx));
}

struct Field(Entity<InputState>);

impl Render for Field {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div().w(px(200.)).h(px(30.)).child(self.0.clone())
    }
}

fn field(cx: &mut TestAppContext) -> (Entity<InputState>, &mut VisualTestContext) {
    cx.update(gpui_base::init);
    let state = Rc::new(RefCell::new(None));
    let (_, cx) = cx.add_window_view({
        let state = state.clone();
        move |window, cx| {
            let input = cx.new(|cx| InputState::new(window, cx).default_value("text"));
            *state.borrow_mut() = Some(input.clone());
            Field(input)
        }
    });
    let input = state.borrow().clone().expect("the input was made");
    (input, cx)
}

#[gpui::test]
fn the_clock_hides_the_caret_or_holds_it_steady(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let (input, cx) = field(cx);
    cx.update(|window, cx| {
        window.activate_window();
        input.update(cx, |input, cx| input.focus(window, cx));
    });
    cx.run_until_parked();
    let carets = |cx: &mut VisualTestContext| {
        draw(cx);
        cx.update(|window, _| {
            let width = window.scale_factor();
            window
                .painted_quads()
                .iter()
                .filter(|quad| quad.bounds.size.width.0 == width)
                .count()
        })
    };
    let blink = |cx: &mut VisualTestContext| {
        cx.executor().advance_clock(500 * MS);
        cx.run_until_parked();
        carets(cx)
    };
    let blinking: Vec<_> = (0..4).map(|_| blink(cx)).collect();
    assert!(
        blinking.contains(&0) && blinking.contains(&1),
        "{blinking:?}"
    );

    animation_clock::pause(CaretMode::Initial);
    assert_eq!((0..4).map(|_| blink(cx)).collect::<Vec<_>>(), [1; 4]);
    animation_clock::pause(CaretMode::Hide);
    assert_eq!((0..4).map(|_| blink(cx)).collect::<Vec<_>>(), [0; 4]);
}

#[test]
fn a_finished_clock_completes_toasts_but_does_not_time_them_out() {
    let _clock = Clock::lock();
    let now = Instant::now();
    let mut toasts = ToastManager::new(ToastMotion::sonner());
    let timeout = Some(5_000 * MS);
    toasts.push("toast", (), ToastOptions { timeout }, now);
    assert!(toasts.advance(now, false).presented.is_empty());

    animation_clock::finish(CaretMode::Initial);
    assert_eq!(toasts.advance(now, false).presented, ["toast"]);
    let later = toasts.advance(now, false);
    assert!(!later.changed, "{later:?}");

    toasts.dismiss(&"toast", now);
    assert_eq!(toasts.advance(now, false).removed, [("toast", ())]);
}

#[gpui::test]
fn a_disabled_input_says_so_on_its_own_node(cx: &mut TestAppContext) {
    let _clock = Clock::lock();
    let (input, cx) = field(cx);
    assert!(cx.simulate_a11y_activation());
    for disabled in [false, true] {
        cx.update(|_, cx| {
            input.update(cx, |input, cx| {
                input.set_accessibility(InputAccessibility::new(Some(gpui::Role::TextInput)));
                input.set_disabled(disabled, cx);
            })
        });
        draw(cx);
        let tree = cx.a11y_tree().expect("an accessibility tree");
        let nodes: Vec<&accesskit::Node> = tree
            .nodes
            .iter()
            .map(|(_, node)| node)
            .filter(|node| node.role() == gpui::Role::TextInput)
            .collect();
        assert_eq!(nodes.len(), 1);
        assert_eq!(nodes[0].is_disabled(), disabled);
        assert_eq!(nodes[0].value(), Some("text"));
        assert!(!nodes[0].children().is_empty(), "it keeps its text runs");
    }
}

//! HOB PATCH: animation elements on the animation clock (`gpui::animation_clock`). The clock
//! is the process's, so these tests are a program of their own, and run one at a time.

use gpui::animation_clock::{self, CaretMode};
use gpui::{
    Animation, AnimationExt as _, Context, IntoElement, Pixels, Render, SpringAnimation,
    SpringConfig, Styled as _, TestAppContext, VisualTestContext, Window, div, px,
};
use std::sync::{Mutex, MutexGuard};
use std::time::Duration;
use std::{cell::RefCell, rc::Rc};

static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

/// A paused clock for one test.
fn paused() -> MutexGuard<'static, ()> {
    let guard = ONE_AT_A_TIME.lock().unwrap_or_else(|p| p.into_inner());
    animation_clock::pause(CaretMode::Hide);
    guard
}

fn milliseconds(milliseconds: u64) -> Duration {
    Duration::from_millis(milliseconds)
}

/// Draws an animated element, keeping the deltas it was drawn with.
struct Animated {
    animation: Animation,
    deltas: Rc<RefCell<Vec<f32>>>,
}

impl Render for Animated {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let deltas = self.deltas.clone();
        div().with_animation("animated", self.animation.clone(), move |this, delta| {
            deltas.borrow_mut().push(delta);
            this
        })
    }
}

fn animated(
    cx: &mut TestAppContext,
    animation: Animation,
) -> (Rc<RefCell<Vec<f32>>>, &mut VisualTestContext) {
    let deltas = Rc::new(RefCell::new(Vec::new()));
    let (_, cx) = cx.add_window_view(|_, _| Animated {
        animation,
        deltas: deltas.clone(),
    });
    (deltas, cx)
}

/// Draws the window again, as whoever changes the clock does.
fn redraw(cx: &mut VisualTestContext) {
    cx.update(|window, _| window.refresh());
    cx.run_until_parked();
}

#[gpui::test]
fn an_animation_follows_the_clock(cx: &mut TestAppContext) {
    let _clock = paused();
    let (deltas, cx) = animated(cx, Animation::new(Duration::from_secs(1)));
    assert_eq!(*deltas.borrow().last().unwrap(), 0.);

    animation_clock::advance(milliseconds(250), CaretMode::Hide);
    redraw(cx);
    assert_eq!(*deltas.borrow().last().unwrap(), 0.25);
    redraw(cx);
    assert_eq!(*deltas.borrow().last().unwrap(), 0.25);

    animation_clock::finish(CaretMode::Hide);
    redraw(cx);
    assert_eq!(*deltas.borrow().last().unwrap(), 1.);
}

#[gpui::test]
fn a_finished_repeating_animation_is_at_its_start(cx: &mut TestAppContext) {
    let _clock = paused();
    let (deltas, cx) = animated(cx, Animation::new(Duration::from_secs(1)).repeat());
    animation_clock::advance(milliseconds(1750), CaretMode::Hide);
    redraw(cx);
    assert_eq!(*deltas.borrow().last().unwrap(), 0.75);

    animation_clock::finish(CaretMode::Hide);
    redraw(cx);
    assert_eq!(*deltas.borrow().last().unwrap(), 0.);
}

#[gpui::test]
fn steps_and_capped_frames_wait_while_the_clock_stands_still(cx: &mut TestAppContext) {
    let second = Animation::new(Duration::from_secs(1)).repeat();
    for animation in [second.clone().with_steps(4), second.with_max_fps(4.)] {
        let _clock = paused();
        let (deltas, cx) = animated(cx, animation);
        // Far from the executor's time, in which re-renders are due.
        animation_clock::advance(milliseconds(10_250), CaretMode::Hide);
        redraw(cx);
        assert_eq!(*deltas.borrow().last().unwrap(), 0.25);

        let drawn = deltas.borrow().len();
        cx.executor().advance_clock(Duration::from_secs(5));
        cx.run_until_parked();
        assert_eq!(deltas.borrow().len(), drawn, "drawn while time stood still");

        animation_clock::resume(CaretMode::Hide);
        redraw(cx);
        let drawn = deltas.borrow().len();
        for _ in 0..3 {
            cx.executor().advance_clock(milliseconds(260));
            cx.run_until_parked();
        }
        assert!(
            deltas.borrow().len() >= drawn + 3,
            "not drawn again after resuming: {:?}",
            deltas.borrow()
        );
    }
}

struct Sprung {
    target: Pixels,
    positions: Rc<RefCell<Vec<Pixels>>>,
}

impl Render for Sprung {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let positions = self.positions.clone();
        let spring = SpringAnimation::new(SpringConfig::new(100., 2., 1.)).to(self.target);
        div().with_spring("sprung", spring, move |this, position| {
            positions.borrow_mut().push(position);
            this.left(position)
        })
    }
}

#[gpui::test]
fn a_spring_follows_the_clock(cx: &mut TestAppContext) {
    let _clock = paused();
    let positions = Rc::new(RefCell::new(Vec::new()));
    let (view, cx) = cx.add_window_view(|_, _| Sprung {
        target: px(0.),
        positions: positions.clone(),
    });
    let last = || *positions.borrow().last().unwrap();
    view.update(cx, |view, cx| {
        view.target = px(100.);
        cx.notify();
    });
    cx.run_until_parked();
    assert_eq!(last(), px(0.));

    animation_clock::advance(milliseconds(50), CaretMode::Hide);
    redraw(cx);
    let moving = last();
    assert!(px(0.) < moving && moving < px(100.), "{moving:?}");
    redraw(cx);
    assert_eq!(last(), moving);

    animation_clock::finish(CaretMode::Hide);
    redraw(cx);
    assert_eq!(last(), px(100.));
}

//! Containers that scroll, `<scroll>` and those with a class as `overflow-y-auto`: the offset they keep between frames, the offset the view asks
//! for (`scroll_request` with `scroll_top` or `scroll_to`), throttled `phx-scroll`
//! reports, and the scrollbar, which `UI.data_table` and `UI.virtual_list` draw too when
//! asked to (`collection_scrollbar`).
//!
//! A container's state lives in its window's element state under its id, so it belongs to
//! that window of that runtime and goes (offset included) with the first frame drawn
//! without the container, as gpui's own element state does.

use crate::event::ScrollGeometry;
use crate::event_queue::Reported;
use crate::*;
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    time::Duration,
};

/// `phx-scroll` reports are at most this far apart; a burst's last offset always follows.
const REPORT_INTERVAL: Duration = Duration::from_millis(50);
/// The scrollbar's gutter, in template points.
const SCROLLBAR_WIDTH: f32 = 10.0;
/// The thumb's thickness inside the gutter and its shortest length, in template points.
const THUMB_WIDTH: f32 = 6.0;
const MIN_THUMB_LENGTH: f32 = 18.0;
/// A thumb drawn over the content: what it leaves free at its side and at the view's ends.
const OVER_SIDE: f32 = 4.0;
const OVER_ENDS: f32 = 6.0;

/// Where a container's scrollbar is drawn while its content overflows.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Scrollbar {
    Hidden,
    /// Beside the content, in a gutter laid out this wide this frame (window points; 0
    /// until the overflow has been laid out).
    Gutter(f32),
    /// Over the content's right edge, taking no room (`scrollbar="always"`).
    Over,
}

impl Scrollbar {
    pub(crate) fn gutter(self) -> f32 {
        match self {
            Self::Gutter(width) => width,
            Self::Hidden | Self::Over => 0.0,
        }
    }
}

/// The scrollbars of a container this frame.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Bars {
    pub(crate) right: Scrollbar,
    pub(crate) bottom: Scrollbar,
}

impl Bars {
    pub(crate) const NONE: Self = Self {
        right: Scrollbar::Hidden,
        bottom: Scrollbar::Hidden,
    };

    /// Whether there is a gutter just where the content overflows.
    fn settled(self, handle: &gpui::ScrollHandle) -> bool {
        let along = |axis, bar: Scrollbar| match bar {
            Scrollbar::Gutter(width) => (width > 0.0) == (position_along(handle, axis).1 > 0.0),
            Scrollbar::Hidden | Scrollbar::Over => true,
        };
        along(gpui::Axis::Vertical, self.right) && along(gpui::Axis::Horizontal, self.bottom)
    }

    /// The part of `view` that the gutters leave to the content.
    fn inner(self, mut view: gpui::Bounds<gpui::Pixels>) -> gpui::Bounds<gpui::Pixels> {
        let left =
            |size: gpui::Pixels, bar: Scrollbar| (size - gpui::px(bar.gutter())).max(gpui::px(0.0));
        view.size.width = left(view.size.width, self.right);
        view.size.height = left(view.size.height, self.bottom);
        view
    }

    /// The track and the thumb of the one along `axis`, `upright`, in `view`. `rows` and `columns` as for
    /// `along`.
    pub(crate) fn drawn(
        self,
        axis: gpui::Axis,
        rows: &gpui::ScrollHandle,
        columns: Option<&gpui::ScrollHandle>,
        view: gpui::Bounds<gpui::Pixels>,
        ui_scale: f32,
    ) -> Option<(gpui::Bounds<gpui::Pixels>, gpui::Bounds<gpui::Pixels>)> {
        let (bar, other) = match axis {
            gpui::Axis::Vertical => (self.right, self.bottom),
            gpui::Axis::Horizontal => (self.bottom, self.right),
        };
        // Neither is in the corner.
        let corner = match other {
            Scrollbar::Over
                if position_along(along(rows, columns, axis.invert()), axis.invert()).1 > 0.0 =>
            {
                (THUMB_WIDTH + OVER_SIDE) * ui_scale
            }
            other => other.gutter(),
        };
        let mut view = upright(axis, view);
        view.size.height = (view.size.height - gpui::px(corner)).max(gpui::px(0.0));
        let (offset, max) = position_along(along(rows, columns, axis), axis);
        thumb(view, offset, max, bar, ui_scale)
    }
}

impl Default for Bars {
    fn default() -> Self {
        Self::NONE
    }
}

#[derive(Default)]
pub(crate) struct ScrollState {
    pub(crate) handle: gpui::ScrollHandle,
    /// What scrolls sideways on its own around the content (`along`).
    columns: Option<gpui::ScrollHandle>,
    /// The last `scroll_request` applied.
    request: u64,
    /// The id of an element inside to scroll into view this frame (`scroll_to`).
    reveal: Option<String>,
    report: Report,
    /// Of the scrollbar along each `gpui::Axis`.
    bars: [BarState; 2],
    /// Those of the frame being drawn (`show`).
    shown: Bars,
    scroll_x: bool,
    /// Whether the last frame made it a Tab stop (`KeyboardStop`).
    tab_stop: bool,
    focus: Option<gpui::FocusHandle>,
}

impl ScrollState {
    fn along(&self, axis: gpui::Axis) -> &gpui::ScrollHandle {
        along(&self.handle, self.columns.as_ref(), axis)
    }
}

#[derive(Default)]
struct BarState {
    /// Where on the thumb the pointer holds it while dragging, from the thumb's start.
    grab: Option<f32>,
    hovered: bool,
}

#[derive(Default)]
struct Report {
    sent: Reported<ScrollGeometry>,
    latest: Option<ScrollGeometry>,
    /// The executor's clock: the deterministic one in native tests.
    sent_at: Option<gpui::animation_clock::Instant>,
    timer: bool,
    /// The `phx-scroll` the container was last drawn with: a held report goes to it only.
    event: Option<String>,
}

pub(crate) type SharedScroll = Rc<RefCell<ScrollState>>;

/// The scroll state of the container `id` renders, from the window's element state.
pub(crate) fn state(id: &str, window: &mut gpui::Window) -> SharedScroll {
    let key = gpui::ElementId::Name(format!("hob-scroll-state-{id}").into());
    window.with_global_id(key, |global_id, window| {
        window.with_element_state(global_id, |state: Option<SharedScroll>, _window| {
            let state = state.unwrap_or_default();
            (state.clone(), state)
        })
    })
}

/// What makes a container scroll, besides what is drawn over its content (`overlay`).
#[derive(Clone)]
pub(crate) struct Scrolling {
    pub(crate) handle: gpui::ScrollHandle,
    pub(crate) scroll_x: bool,
    pub(crate) scroll_y: bool,
}

impl Scrolling {
    /// How far it can scroll to the right and down.
    fn max(&self) -> (f32, f32) {
        let max = self.handle.max_offset();
        let along = |scrolls: bool, max: gpui::Pixels| if scrolls { f32::from(max) } else { 0.0 };
        (along(self.scroll_x, max.x), along(self.scroll_y, max.y))
    }

    /// Whether `key` moved the content.
    fn by_key(&self, key: &str, shift: bool, line: f32, bars: Bars) -> bool {
        let size = bars.inner(self.handle.inside()).size;
        let (offset, max) = (self.handle.offset(), self.max());
        let at = (
            (-f32::from(offset.x)).clamp(0.0, max.0),
            (-f32::from(offset.y)).clamp(0.0, max.1),
        );
        let size = (f32::from(size.width), f32::from(size.height));
        let Some((x, y)) = key_position(key, shift, at, max, size, line) else {
            return false;
        };
        self.handle
            .set_offset(gpui::point(gpui::px(-x), gpui::px(-y)));
        true
    }

    /// Whether the content has moved from where it was `before`. The wheel is added past the ends
    /// too, and cut off in the next frame.
    fn moved(&self, before: gpui::Point<gpui::Pixels>) -> bool {
        let (offset, max) = (self.handle.offset(), self.handle.max_offset());
        let within = |offset: gpui::Pixels, max: gpui::Pixels| offset.clamp(-max, gpui::px(0.));
        (self.scroll_y && within(before.y, max.y) != within(offset.y, max.y))
            || (self.scroll_x && within(before.x, max.x) != within(offset.x, max.x))
    }

    /// As in a browser, one in another keeps the wheel until it is at its end. gpui has added the
    /// turn when this hears of it.
    fn keep_wheel(
        self,
    ) -> impl Fn(&gpui::ScrollEvent, &mut gpui::Window, &mut gpui::App) + 'static {
        let last = Cell::new(self.handle.offset());
        move |_event, _window, cx| {
            if self.moved(last.replace(self.handle.offset())) {
                cx.stop_propagation();
            }
        }
    }

    /// A scroll container is a node of its own for a screen reader, unless the template gives it
    /// another role. AccessKit's pinned macOS adapter (accesskit_macos 0.26.3) maps
    /// `Role::ScrollView` to `AXUnknown`, which VoiceOver skips, so macOS gets `Role::Group`.
    pub(crate) fn apply(
        self,
        element: gpui::Stateful<gpui::Div>,
        without_role: bool,
    ) -> gpui::Stateful<gpui::Div> {
        use gpui::{InteractiveElement, StatefulInteractiveElement};

        let mut element = element;
        if self.scroll_x {
            element = element.overflow_x_scroll();
        }
        if self.scroll_y {
            element = element.overflow_y_scroll();
        }
        if self.scroll_x != self.scroll_y {
            // A wheel that turns up and down never moves what only scrolls sideways, and the other
            // way round: it is for what is around it. Shift makes a wheel turn sideways.
            element = element.restrict_scroll_to_axis();
        }
        let element = element
            .track_scroll(&self.handle)
            .on_scroll(self.keep_wheel());
        if !without_role {
            return element;
        }
        element.role(if cfg!(target_os = "macos") {
            gpui::Role::Group
        } else {
            gpui::Role::ScrollView
        })
    }
}

/// How far an arrow scrolls, as in Chrome, and what a page leaves of the one before.
const LINE: f32 = 40.0;
const PAGE: f32 = 0.875;

/// Where `key` brings content that is at `offset` and can go to `max`, both from 0 up, in a view of
/// `size`.
fn key_position(
    key: &str,
    shift: bool,
    offset: (f32, f32),
    max: (f32, f32),
    size: (f32, f32),
    line: f32,
) -> Option<(f32, f32)> {
    let (x, y) = offset;
    let page = size.1 * PAGE;
    let to = match (key, shift) {
        ("up", false) => (x, y - line),
        ("down", false) => (x, y + line),
        ("left", false) => (x - line, y),
        ("right", false) => (x + line, y),
        ("pageup", false) | ("space", true) => (x, y - page),
        ("pagedown", false) | ("space", false) => (x, y + page),
        ("home", false) => (x, 0.0),
        ("end", false) => (x, max.1),
        _ => return None,
    };
    let to = (to.0.clamp(0.0, max.0), to.1.clamp(0.0, max.1));
    // At its end: the key is for what is around it.
    (to != offset).then_some(to)
}

/// As in a browser, a container that scrolls answers the keys that nothing in it took, and is a Tab stop
/// while it has more than it shows and nothing in it is one. Without that its end can't be read
/// without a mouse.
pub(crate) struct KeyboardStop {
    state: SharedScroll,
    scrolling: Scrolling,
    focus: gpui::FocusHandle,
    /// Draws the ring over the content, which would cover one behind it.
    ring: bool,
    mark: Rc<Cell<usize>>,
}

impl KeyboardStop {
    /// `focus` is the container's. `ring`: the template has no `focus-visible` style for it.
    pub(crate) fn new(
        state: SharedScroll,
        scrolling: Scrolling,
        focus: gpui::FocusHandle,
        ring: bool,
    ) -> Self {
        Self {
            state,
            scrolling,
            focus,
            ring,
            mark: Rc::default(),
        }
    }

    /// Painted before the container's children.
    pub(crate) fn before(&self) -> gpui::AnyElement {
        let mark = self.mark.clone();
        painted(move |window, _cx| mark.set(window.painted_focus_mark()))
    }

    /// Painted after them: now it is known whether Tab stops at one.
    pub(crate) fn after(&self) -> gpui::AnyElement {
        let (state, mark) = (self.state.clone(), self.mark.clone());
        let (focus, ring, scrolling) = (self.focus.clone(), self.ring, self.scrolling.clone());
        painted(move |window, cx| {
            let max = scrolling.max();
            let overflows = max.0 > 0.0 || max.1 > 0.0;
            let stop = overflows && !window.painted_tab_stop_since(mark.get());
            if std::mem::replace(&mut state.borrow_mut().tab_stop, stop) != stop {
                redraw_after_frame(window, cx);
            }
            if ring && window.last_input_was_keyboard() && focus.is_focused(window) {
                super::state_style::paint_focus_ring(scrolling.handle.bounds(), window, cx);
            }
        })
    }

    /// Whether the container can have the focus. One that has it keeps it when it is a stop no more: else
    /// neither it nor what is around it would hear of a key.
    pub(crate) fn takes_focus(&self, window: &gpui::Window) -> bool {
        self.state.borrow().tab_stop || self.focus.is_focused(window)
    }

    /// `track`: the element is given the focus handle.
    /// `root`: whose app may have asked for the key, which goes before scrolling.
    pub(crate) fn apply(
        self,
        element: gpui::Div,
        track: bool,
        ui_scale: f32,
        root: gpui::WeakEntity<crate::ElixirRoot>,
    ) -> gpui::Div {
        use gpui::InteractiveElement;

        let element = if track {
            let stop = self.state.borrow().tab_stop;
            element.track_focus(&self.focus.clone().tab_stop(stop))
        } else {
            element
        };
        let (focus, scrolling, state) = (self.focus, self.scrolling, self.state);
        element.on_key_down(move |event, window, cx| {
            let keystroke = &event.keystroke;
            let modifiers = gpui::Modifiers {
                shift: false,
                ..keystroke.modifiers
            };
            // A field hears of a space only after everything around it.
            if modifiers.modified() || (keystroke.key == "space" && !focus.is_focused(window)) {
                return;
            }
            // It is stopped here, and the app hears only of keys that nothing stopped.
            if root
                .upgrade()
                .is_some_and(|root| crate::ElixirRoot::asks_for(root, event, window, cx))
            {
                return;
            }
            let (shift, bars) = (keystroke.modifiers.shift, state.borrow().shown);
            if scrolling.by_key(&keystroke.key, shift, LINE * ui_scale, bars) {
                window.refresh();
                cx.stop_propagation();
            }
        })
    }
}

fn painted(paint: impl FnOnce(&mut gpui::Window, &mut gpui::App) + 'static) -> gpui::AnyElement {
    use gpui::{IntoElement, Styled};

    gpui::canvas(
        |_bounds, _window, _cx| {},
        move |_bounds, _prepaint, window, cx| paint(window, cx),
    )
    .absolute()
    .size_0()
    .into_any_element()
}

/// For a collection whose rows scroll by `rows`: what is around it gets the wheel only when they are at
/// their end.
#[cfg(feature = "components")]
pub(crate) fn keep_wheel(
    rows: &gpui::UniformListScrollHandle,
) -> impl Fn(&gpui::ScrollEvent, &mut gpui::Window, &mut gpui::App) + 'static {
    Scrolling {
        handle: rows.0.borrow().base_handle.clone(),
        scroll_x: false,
        scroll_y: true,
    }
    .keep_wheel()
}

/// The same for a list whose rows have heights of their own. It stops at its ends at once, so what
/// counts is where it was before.
#[cfg(feature = "components")]
pub(crate) fn keep_list_wheel(
    list: gpui::ListState,
) -> impl Fn(&gpui::ScrollEvent, &mut gpui::Window, &mut gpui::App) + 'static {
    let last = Cell::new(list.scroll_px_offset_for_scrollbar().y);
    move |_event, _window, cx| {
        let now = list.scroll_px_offset_for_scrollbar().y;
        if last.replace(now) != now {
            cx.stop_propagation();
        }
    }
}

/// From this frame on the container has `bars`. What was scrolled to its end stays so where one
/// takes more room than before; the clamp of this frame cuts off what is past it.
pub(crate) fn show(state: &SharedScroll, bars: Bars, scroll_x: bool) {
    use gpui::Along;

    let mut state = state.borrow_mut();
    let before = std::mem::replace(&mut state.shown, bars);
    state.scroll_x = scroll_x;
    for (axis, more) in [
        (
            gpui::Axis::Horizontal,
            bars.right.gutter() - before.right.gutter(),
        ),
        (
            gpui::Axis::Vertical,
            bars.bottom.gutter() - before.bottom.gutter(),
        ),
    ] {
        let (offset, end) = position_along(&state.handle, axis);
        if more > 0.0 && end > 0.0 && offset >= end {
            let past = |offset| offset - gpui::px(more);
            let offset = state.handle.offset().apply_along(axis, past);
            state.handle.set_offset(offset);
        }
    }
}

/// The focus handle of the container, for when it is a Tab stop.
pub(crate) fn focus(state: &SharedScroll, cx: &mut gpui::App) -> gpui::FocusHandle {
    let mut state = state.borrow_mut();
    state.focus.get_or_insert_with(|| cx.focus_handle()).clone()
}

/// Applies a new `scroll_request`: scroll to `scroll_to` (`"top"`, `"bottom"` or the id
/// of an element inside) or else to `scroll_top` (window points from the top).
pub(crate) fn apply_request(state: &SharedScroll, request: u64, top: f32, to: Option<String>) {
    let mut state = state.borrow_mut();
    if request == 0 || state.request == request {
        return;
    }
    state.request = request;
    state.reveal = None;
    let mut offset = state.handle.offset();
    match to.as_deref() {
        Some("bottom") => state.handle.scroll_to_bottom(),
        Some("top") => {
            offset.y = gpui::px(0.);
            state.handle.set_offset(offset);
        }
        Some(_id) => state.reveal = to,
        // Clamped to the content when the container is laid out.
        None => {
            offset.y = gpui::px(-top.max(0.0));
            state.handle.set_offset(offset);
        }
    }
}

/// The element id a container's children should look for to scroll into view.
pub(crate) fn pending_reveal(state: &SharedScroll) -> Option<String> {
    state.borrow().reveal.clone()
}

/// A child for the element `id` asked to be revealed: once laid out, it scrolls the
/// container the least that shows it whole (its top, when it is taller than the view).
pub(crate) fn revealer(state: SharedScroll, id: String) -> gpui::AnyElement {
    use gpui::{IntoElement, Styled};

    gpui::canvas(
        move |target, window, cx| {
            let target = crate::inspect::with_border(target, window);
            let state = state.borrow_mut();
            if state.reveal.as_deref() != Some(id.as_str()) {
                return;
            }
            let view = state.shown.inner(state.handle.inside());
            let mut offset = state.handle.offset();
            if target.size.height > view.size.height || target.top() < view.top() {
                offset.y += view.top() - target.top();
            } else if target.bottom() > view.bottom() {
                offset.y -= target.bottom() - view.bottom();
            }
            if !state.scroll_x {
            } else if target.size.width > view.size.width || target.left() < view.left() {
                offset.x += view.left() - target.left();
            } else if target.right() > view.right() {
                offset.x -= target.right() - view.right();
            }
            if offset != state.handle.offset() {
                state.handle.set_offset(offset);
                redraw_after_frame(window, cx);
            }
        },
        |_bounds, _prepaint, _window, _cx| {},
    )
    .absolute()
    .inset_0()
    .into_any_element()
}

/// The scrollbar of a `<scroll>`: `shown` in a gutter it takes, in window points, while the
/// content overflows, or `always` over the content.
pub(crate) fn scrollbar(
    state: &SharedScroll,
    axis: gpui::Axis,
    shown: bool,
    always: bool,
    ui_scale: f32,
) -> Scrollbar {
    let overflows = position_along(&state.borrow().handle, axis).1 > 0.0;
    match (shown, always) {
        (_, true) => Scrollbar::Over,
        (true, false) if overflows => Scrollbar::Gutter(SCROLLBAR_WIDTH * ui_scale),
        (true, false) => Scrollbar::Gutter(0.0),
        (false, false) => Scrollbar::Hidden,
    }
}

/// What scrolls along `axis`: `rows` both ways, or `columns` sideways where these scroll on their own (a
/// data table's).
fn along<'a>(
    rows: &'a gpui::ScrollHandle,
    columns: Option<&'a gpui::ScrollHandle>,
    axis: gpui::Axis,
) -> &'a gpui::ScrollHandle {
    match axis {
        gpui::Axis::Vertical => rows,
        gpui::Axis::Horizontal => columns.unwrap_or(rows),
    }
}

/// The view a scrollbar belongs to: that of `rows`, as wide as `columns` when these scroll
/// sideways on their own (a data table's).
pub(crate) fn view(
    rows: &gpui::ScrollHandle,
    columns: Option<&gpui::ScrollHandle>,
) -> gpui::Bounds<gpui::Pixels> {
    let mut view = rows.inside();
    if let Some(columns) = columns {
        view.origin.x = columns.inside().origin.x;
        view.size.width = columns.inside().size.width;
    }
    view
}

/// Where the thumb is drawn for a view of `view` scrolled `offset` of `max` points down:
/// `(track, thumb)`. None when nothing overflows or no scrollbar is shown.
pub(crate) fn thumb(
    view: gpui::Bounds<gpui::Pixels>,
    offset: f32,
    max: f32,
    scrollbar: Scrollbar,
    ui_scale: f32,
) -> Option<(gpui::Bounds<gpui::Pixels>, gpui::Bounds<gpui::Pixels>)> {
    let shown = f32::from(view.size.height);
    let min_length = MIN_THUMB_LENGTH * ui_scale;
    // Over the content a short view keeps half of itself for the track and half of that
    // for the thumb to move in: it scrolls wherever the content overflows.
    let (width, ends, min_length) = match scrollbar {
        Scrollbar::Hidden => return None,
        Scrollbar::Gutter(width) => (width, 0.0, min_length),
        Scrollbar::Over => {
            let ends = (OVER_ENDS * ui_scale).min(shown / 4.0);
            (
                (THUMB_WIDTH + 2.0 * OVER_SIDE) * ui_scale,
                ends,
                min_length.min((shown - 2.0 * ends) / 2.0),
            )
        }
    };
    let height = shown - 2.0 * ends;
    if max <= 0.0 || height <= 0.0 || width <= 0.0 {
        return None;
    }
    let length = (height * shown / (shown + max)).max(min_length).min(height);
    let start = offset.clamp(0.0, max) / max * (height - length);
    let track = gpui::Bounds::new(
        gpui::point(view.right() - gpui::px(width), view.top() + gpui::px(ends)),
        gpui::size(gpui::px(width), gpui::px(height)),
    );
    let inset = (width - THUMB_WIDTH * ui_scale).max(0.0) / 2.0;
    let thumb = gpui::Bounds::new(
        gpui::point(
            track.left() + gpui::px(inset),
            track.top() + gpui::px(start),
        ),
        gpui::size(gpui::px(width - 2.0 * inset), gpui::px(length)),
    );
    Some((track, thumb))
}

/// How far down a container is scrolled and can be, in window points: `(offset, max)`.
/// Exactly +0.0 at the top.
pub(crate) fn position(handle: &gpui::ScrollHandle) -> (f32, f32) {
    position_along(handle, gpui::Axis::Vertical)
}

fn position_along(handle: &gpui::ScrollHandle, axis: gpui::Axis) -> (f32, f32) {
    use gpui::Along;

    let offset = -f32::from(handle.offset().along(axis));
    let max = f32::from(handle.max_offset().along(axis));
    (
        if offset > 0.0 { offset } else { 0.0 },
        if max > 0.0 { max } else { 0.0 },
    )
}

/// The hitboxes of a container's content: those inserted between `before` and `after`, two
/// children of the container around it. A scrollbar drawn over the content covers them.
#[derive(Clone, Default)]
pub(crate) struct Content(Rc<[Cell<Option<gpui::HitboxId>>; 2]>);

impl Content {
    pub(crate) fn before(&self) -> gpui::AnyElement {
        self.mark(0)
    }

    pub(crate) fn after(&self) -> gpui::AnyElement {
        self.mark(1)
    }

    fn mark(&self, end: usize) -> gpui::AnyElement {
        use gpui::{IntoElement, Styled};

        let marks = self.0.clone();
        gpui::canvas(
            move |_bounds, window, _cx| marks[end].set(Some(window.insert_hitbox_mark())),
            |_bounds, _prepaint, _window, _cx| {},
        )
        .absolute()
        .size_0()
        .into_any_element()
    }

    /// How a hitbox over the content behaves, once both marks are in this frame.
    fn cover(&self) -> gpui::HitboxBehavior {
        match (self.0[0].get(), self.0[1].get()) {
            (Some(first), Some(last)) => gpui::HitboxBehavior::Cover { first, last },
            _ => gpui::HitboxBehavior::Normal,
        }
    }
}

/// What the container's last child (drawn over its content) does: report its offset to
/// `phx-scroll`, and draw and drive the scrollbar.
pub(crate) struct Overlay {
    pub(crate) state: SharedScroll,
    /// `Vertical` for the scrollbar at the right.
    pub(crate) axis: gpui::Axis,
    pub(crate) bars: Bars,
    pub(crate) event: Option<String>,
    /// What a scrollbar over the content covers.
    pub(crate) content: Option<Content>,
    pub(crate) runtime: SharedRuntime,
    pub(crate) window_id: u64,
}

/// A scrollbar at the bottom is reckoned as one at the right, with x and y exchanged.
pub(crate) fn upright(
    axis: gpui::Axis,
    bounds: gpui::Bounds<gpui::Pixels>,
) -> gpui::Bounds<gpui::Pixels> {
    match axis {
        gpui::Axis::Vertical => bounds,
        gpui::Axis::Horizontal => gpui::Bounds::new(
            gpui::point(bounds.origin.y, bounds.origin.x),
            gpui::size(bounds.size.height, bounds.size.width),
        ),
    }
}

/// `track` and `thumb` are `upright`.
struct Bar {
    axis: gpui::Axis,
    track: gpui::Bounds<gpui::Pixels>,
    thumb: gpui::Bounds<gpui::Pixels>,
    hitbox: gpui::Hitbox,
    max: f32,
    colors: BarColors,
    /// Drawn over content, which may have a pointer of its own there.
    over: bool,
}

struct BarColors {
    track: gpui::Hsla,
    thumb: gpui::Hsla,
    /// The thumb under the pointer, or held.
    active: gpui::Hsla,
}

impl BarColors {
    /// The theme's scrollbar colours over content; beside it the text's colour, faint,
    /// unless the application gives a `scrollbar_thumb` of its own.
    fn of(scrollbar: Scrollbar, window: &gpui::Window, cx: &gpui::App) -> Self {
        #[cfg(feature = "components")]
        {
            use gpui_component::ActiveTheme;

            let given = crate::theme_colors::AppColors::of(cx).scrollbar_thumb;
            if scrollbar == Scrollbar::Over || given {
                let theme = cx.theme();
                return Self {
                    track: theme.scrollbar,
                    thumb: theme.scrollbar_thumb,
                    active: theme.scrollbar_thumb_hover,
                };
            }
        }
        #[cfg(not(feature = "components"))]
        let _ = (scrollbar, cx);
        let text = window.text_style().color;
        Self {
            track: gpui::transparent_black(),
            thumb: text.opacity(0.25),
            active: text.opacity(0.45),
        }
    }
}

/// The scrollbars of a collection that scrolls through `rows` (and sideways through `columns`, if it has
/// them), over its content: its last children, once the rows are laid out.
#[cfg(feature = "components")]
pub(crate) fn collection_scrollbar(
    id: &str,
    rows: gpui::ScrollHandle,
    columns: Option<gpui::ScrollHandle>,
    content: Content,
    context: &mut super::ElementRenderContext<'_, '_>,
) -> Vec<gpui::AnyElement> {
    let bars = Bars {
        right: Scrollbar::Over,
        bottom: if columns.is_some() {
            Scrollbar::Over
        } else {
            Scrollbar::Hidden
        },
    };
    let state = state(id, context.window);
    {
        let mut state = state.borrow_mut();
        state.handle = rows;
        state.columns = columns;
    }
    [gpui::Axis::Vertical, gpui::Axis::Horizontal]
        .into_iter()
        .filter(|axis| *axis == gpui::Axis::Vertical || bars.bottom != Scrollbar::Hidden)
        .map(|axis| {
            overlay(Overlay {
                state: state.clone(),
                axis,
                bars,
                event: None,
                content: Some(content.clone()),
                runtime: context.runtime.clone(),
                window_id: context.window_id,
            })
        })
        .collect()
}

pub(crate) fn overlay(overlay: Overlay) -> gpui::AnyElement {
    use gpui::{IntoElement, Styled};

    let Overlay {
        state,
        axis,
        bars,
        event,
        content,
        runtime,
        window_id,
    } = overlay;
    let paint_state = state.clone();
    let scrollbar = match axis {
        gpui::Axis::Vertical => bars.right,
        gpui::Axis::Horizontal => bars.bottom,
    };
    gpui::canvas(
        move |_bounds, window, cx| {
            let ui_scale = runtime.ui_scale();
            let (view, offset, max) = {
                let mut scroll = state.borrow_mut();
                if axis == gpui::Axis::Vertical {
                    // Revealed by now if the element was there to reveal. Not while a gutter is
                    // still to come: the element could be behind it.
                    if bars.settled(&scroll.handle) {
                        scroll.reveal = None;
                    }
                    scroll.report.event = event.clone();
                }
                let (offset, max) = position_along(scroll.along(axis), axis);
                (view(&scroll.handle, scroll.columns.as_ref()), offset, max)
            };
            if let Some(event) = &event {
                let points = |value: f32| f64::from(value / ui_scale);
                let view = bars.inner(view);
                let geometry = ScrollGeometry {
                    offset_y: points(offset),
                    max_offset_y: points(max),
                    viewport_height: points(f32::from(view.size.height)),
                    content_height: points(f32::from(view.size.height) + max),
                };
                report(&state, geometry, &runtime, window_id, event, cx);
            }
            // Overflow began or ended: lay the gutter out again.
            if let Scrollbar::Gutter(width) = scrollbar {
                if (width > 0.0) != (max > 0.0) {
                    redraw_after_frame(window, cx);
                }
            }
            let (track, thumb) = {
                let scroll = state.borrow();
                bars.drawn(
                    axis,
                    &scroll.handle,
                    scroll.columns.as_ref(),
                    view,
                    ui_scale,
                )?
            };
            let over = scrollbar == Scrollbar::Over;
            // The pointer on a strip over the content is on nothing in the content, but
            // still on the container and what is around it.
            let behavior = content.as_ref().map(Content::cover).unwrap_or_default();
            let hitbox = window.insert_hitbox(upright(axis, track), behavior);
            Some(Bar {
                axis,
                track,
                thumb,
                hitbox,
                max,
                colors: BarColors::of(scrollbar, window, cx),
                over,
            })
        },
        move |_bounds, bar, window, _cx| {
            if let Some(bar) = bar {
                paint_bar(paint_state.clone(), bar, window);
            }
        },
    )
    .absolute()
    .inset_0()
    .into_any_element()
}

/// Draws the window again once this frame is done: a refresh while it is drawn does
/// nothing.
pub(crate) fn redraw_after_frame(window: &mut gpui::Window, cx: &mut gpui::App) {
    window.defer(cx, |window, _cx| window.refresh());
}

/// Sends `geometry` to `event` now, or when the report interval since the last one ends
/// to the `phx-scroll` the container has then, if it is still there.
fn report(
    state: &SharedScroll,
    geometry: ScrollGeometry,
    runtime: &SharedRuntime,
    window_id: u64,
    event: &str,
    cx: &mut gpui::App,
) {
    let mut scroll = state.borrow_mut();
    let report = &mut scroll.report;
    let listener = runtime.events.listener();
    if report.timer || report.sent.knows(listener, event, &geometry) {
        report.latest = Some(geometry);
        return;
    }
    let executor = cx.background_executor().clone();
    let now = executor.now();
    let wait = report
        .sent_at
        .map(|at| REPORT_INTERVAL.saturating_sub(now.saturating_duration_since(at)))
        .unwrap_or_default();
    if wait.is_zero() {
        report.sent.is_news(listener, event, geometry.clone());
        report.latest = Some(geometry.clone());
        report.sent_at = Some(now);
        drop(scroll);
        emit(runtime, window_id, event, geometry);
        return;
    }
    report.latest = Some(geometry);
    report.timer = true;
    drop(scroll);
    // Weak: the container's state goes with the first frame drawn without it.
    let state = Rc::downgrade(state);
    let runtime = runtime.clone();
    cx.spawn(async move |_cx| {
        executor.timer(wait).await;
        let Some(state) = state.upgrade() else {
            return;
        };
        let mut scroll = state.borrow_mut();
        let report = &mut scroll.report;
        report.timer = false;
        let (Some(event), Some(geometry)) = (report.event.clone(), report.latest.clone()) else {
            return;
        };
        if report
            .sent
            .is_news(runtime.events.listener(), &event, geometry.clone())
        {
            report.sent_at = Some(executor.now());
            drop(scroll);
            emit(&runtime, window_id, &event, geometry);
        }
    })
    .detach();
}

fn emit(runtime: &SharedRuntime, window_id: u64, event: &str, value: ScrollGeometry) {
    let _ = push_event(
        runtime,
        NativeEvent::Scroll {
            window_id,
            event: event.to_string(),
            value,
        },
    );
}

/// Scrolls to `top` points down, within the content; whether the offset changed.
fn scroll_to(handle: &gpui::ScrollHandle, axis: gpui::Axis, to: f32) -> bool {
    use gpui::Along;

    let (offset, max) = position_along(handle, axis);
    let to = to.clamp(0.0, max);
    if (offset - to).abs() < 0.01 {
        return false;
    }
    handle.set_offset(handle.offset().apply_along(axis, |_offset| gpui::px(-to)));
    true
}

/// The thumb, and the pointer on the track (the gutter, or the strip the thumb moves in):
/// a press on the thumb holds it and moving drags it (anywhere in the window until the
/// release); a press above or below it pages that way.
fn paint_bar(state: SharedScroll, bar: Bar, window: &mut gpui::Window) {
    use gpui::Along;

    let Bar {
        axis,
        track,
        thumb,
        hitbox,
        max,
        colors,
        over,
    } = bar;
    let active = {
        let bar = &state.borrow().bars[axis as usize];
        bar.hovered || bar.grab.is_some()
    };
    let fill = if active { colors.active } else { colors.thumb };
    let radius = thumb.size.width.min(thumb.size.height) / 2.0;
    if over {
        window.set_cursor_style(gpui::CursorStyle::Arrow, &hitbox);
    }
    window.paint_quad(gpui::fill(upright(axis, track), colors.track));
    window.paint_quad(gpui::fill(upright(axis, thumb), fill).corner_radii(radius));

    let travel = f32::from(track.size.height - thumb.size.height);
    let start = f32::from(thumb.top() - track.top());
    let length = f32::from(thumb.size.height);

    let down_state = state.clone();
    let down_hitbox = hitbox.clone();
    window.on_mouse_event(move |event: &gpui::MouseDownEvent, phase, window, cx| {
        if !phase.bubble()
            || event.button != gpui::MouseButton::Left
            || !down_hitbox.is_hovered(window)
        {
            return;
        }
        let y = f32::from(event.position.along(axis) - track.top());
        let mut scroll = down_state.borrow_mut();
        if (start..=start + length).contains(&y) {
            scroll.bars[axis as usize].grab = Some(y - start);
        } else {
            let (offset, _max) = position_along(scroll.along(axis), axis);
            let height = f32::from(track.size.height);
            let page = (height * 0.8).max(height - 40.0);
            scroll_to(
                scroll.along(axis),
                axis,
                offset + if y < start { -page } else { page },
            );
        }
        window.prevent_default();
        window.refresh();
        cx.stop_propagation();
    });

    let move_state = state.clone();
    window.on_mouse_event(move |event: &gpui::MouseMoveEvent, phase, window, cx| {
        if !phase.capture() {
            return;
        }
        let mut scroll = move_state.borrow_mut();
        let hovered = hitbox.is_hovered(window) && upright(axis, thumb).contains(&event.position);
        let changed =
            std::mem::replace(&mut scroll.bars[axis as usize].hovered, hovered) != hovered;
        if let Some(grab) = scroll.bars[axis as usize].grab {
            if !event.dragging() {
                scroll.bars[axis as usize].grab = None;
                window.refresh();
                return;
            }
            let y = f32::from(event.position.along(axis) - track.top()) - grab;
            let top = if travel > 0.0 {
                (y / travel).clamp(0.0, 1.0) * max
            } else {
                0.0
            };
            scroll_to(scroll.along(axis), axis, top);
            window.refresh();
            cx.stop_propagation();
        } else if changed {
            window.refresh();
        }
    });

    window.on_mouse_event(move |event: &gpui::MouseUpEvent, phase, window, cx| {
        if phase.capture()
            && event.button == gpui::MouseButton::Left
            && state.borrow_mut().bars[axis as usize].grab.take().is_some()
        {
            window.refresh();
            cx.stop_propagation();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    fn view(height: f32) -> gpui::Bounds<gpui::Pixels> {
        gpui::Bounds::new(
            gpui::point(gpui::px(10.), gpui::px(20.)),
            gpui::size(gpui::px(200.), gpui::px(height)),
        )
    }

    #[test]
    fn the_rest_offset_is_positive_zero() {
        let handle = gpui::ScrollHandle::new();
        handle.set_offset(gpui::point(gpui::px(0.), gpui::px(-0.)));
        let (offset, max) = position(&handle);
        assert!(offset == 0.0 && offset.is_sign_positive());
        assert!(max == 0.0 && max.is_sign_positive());
    }

    #[test]
    fn the_thumb_spans_the_gutter_in_proportion_to_the_view() {
        // 100 of 400 points show: a quarter of the track, at the top and then the bottom.
        let gutter = Scrollbar::Gutter(10.);
        let (track, top) = thumb(view(100.), 0., 300., gutter, 1.).unwrap();
        assert_eq!(track.left(), gpui::px(200.));
        assert_eq!(top.size.height, gpui::px(25.));
        assert_eq!(top.top(), gpui::px(20.));
        let (_track, bottom) = thumb(view(100.), 300., 300., gutter, 1.).unwrap();
        assert_eq!(bottom.bottom(), gpui::px(120.));
        // Long content keeps a thumb that can be grabbed.
        let (_track, short) = thumb(view(100.), 0., 100_000., gutter, 1.).unwrap();
        assert_eq!(short.size.height, gpui::px(MIN_THUMB_LENGTH));
        assert!(thumb(view(100.), 0., 0., gutter, 1.).is_none());
        assert!(thumb(view(100.), 0., 300., Scrollbar::Hidden, 1.).is_none());
    }

    #[test]
    fn a_thumb_over_the_content_keeps_off_the_view_edges() {
        // 100 of 400 points show, at twice the size: 6 wide, 4 from the side, 6 from the ends.
        for scale in [1., 2.] {
            let size = 100. * scale;
            let at = |offset| {
                thumb(view(size), offset, 3. * size, Scrollbar::Over, scale)
                    .unwrap()
                    .1
            };
            let top = at(0.);
            assert_eq!(top.right(), gpui::px(210. - 4. * scale));
            assert_eq!(top.size.width, gpui::px(6. * scale));
            assert_eq!(top.top(), gpui::px(20. + 6. * scale));
            assert_eq!(top.size.height, gpui::px(22. * scale));
            assert_eq!(at(3. * size).bottom(), gpui::px(20. + size - 6. * scale));
        }
    }

    #[test]
    fn a_thumb_over_the_content_always_has_somewhere_to_go() {
        for scale in [0.5, 1., 1.25, 2.] {
            // From a sliver to a tall view, in template points, hardly or far overflowing.
            for points in (1..=60).chain([100, 600]) {
                let size = points as f32 * scale;
                for max in [0.5 * scale, size, 1000. * size] {
                    let at = |offset| thumb(view(size), offset, max, Scrollbar::Over, scale);
                    let (track, top) = at(0.).expect("content overflows");
                    let (_track, bottom) = at(max).expect("content overflows");
                    let what = format!("{points} points at {scale}, {max} over");
                    assert!(top.size.height > gpui::px(0.), "{what}");
                    assert!(top.top() < bottom.top(), "{what}");
                    assert!(track.top() >= gpui::px(20.), "{what}");
                    assert!(
                        f32::from(bottom.bottom()) <= 20. + size + 0.001,
                        "{what}: {bottom:?}"
                    );
                }
            }
        }
        // The usual distance from the ends as long as half the view is left to the track.
        let (_track, thumb) = thumb(view(24.), 0., 300., Scrollbar::Over, 1.).unwrap();
        assert_eq!(thumb.top(), gpui::px(26.));
    }
}

//! HOB PATCH: bringing an element into view, in every scrolling element around it.
//!
//! What gets the focus by a key has to be seen. `Window::reveal_focus` asks for that, and the next
//! frame, no other, answers: the focused element says where it is, and each scrolling element
//! around it, from the inside out, moves by the shortest way that shows it. The frame after that
//! is drawn with the new offsets. So nobody who turns the wheel is pulled back.

use crate::{Bounds, FocusId, Overflow, Pixels, Point, Style, Window, px};

/// What the next frame brings into view.
pub(crate) enum Reveal {
    Focused,
    #[cfg(any(test, all(debug_assertions, feature = "test-support")))]
    Selector(String),
}

/// An element on its way into view.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Revealed {
    /// Where it is once the scrolling elements looked at so far have moved.
    bounds: Bounds<Pixels>,
    /// What of it they then show.
    seen: Bounds<Pixels>,
}

impl Revealed {
    pub(crate) fn new(bounds: Bounds<Pixels>) -> Self {
        Self {
            bounds,
            seen: bounds,
        }
    }

    pub(crate) fn bounds(&self) -> Bounds<Pixels> {
        self.bounds
    }

    pub(crate) fn seen(&self) -> Bounds<Pixels> {
        self.seen
    }

    pub(crate) fn clip(&mut self, view: Bounds<Pixels>) {
        self.seen = self.seen.intersect(&view);
    }

    /// Moves `offset`, of an element with `style` that shows its content in `view`. Returns
    /// whether it moved.
    pub(crate) fn scroll(
        &mut self,
        view: Bounds<Pixels>,
        style: &Style,
        offset: &mut Point<Pixels>,
    ) -> bool {
        let (target, mut moved) = (self.bounds, Point::default());
        if style.overflow.x == Overflow::Scroll {
            let by = shortest(view.left(), view.right(), target.left(), target.right());
            moved.x = (offset.x + by).min(px(0.)) - offset.x;
        }
        if style.overflow.y == Overflow::Scroll {
            let by = shortest(view.top(), view.bottom(), target.top(), target.bottom());
            moved.y = (offset.y + by).min(px(0.)) - offset.y;
        }
        *offset += moved;
        self.bounds.origin += moved;
        self.seen.origin += moved;
        moved != Point::default()
    }
}

/// How far to move what lies from `start` to `end` to show it from `from` to `to`: its start, if
/// it is longer than that.
fn shortest(from: Pixels, to: Pixels, start: Pixels, end: Pixels) -> Pixels {
    // Layout is rounded to the screen's pixels.
    const ROUNDING: Pixels = px(0.5);
    if start >= from - ROUNDING && end <= to + ROUNDING {
        px(0.)
    } else if start < from || end - start > to - from {
        from - start
    } else {
        to - end
    }
}

impl Window {
    /// Has the next frame bring the focused element into view.
    pub fn reveal_focus(&mut self) {
        self.reveal_next = Some(Reveal::Focused);
        self.refresh();
    }

    /// Has the next frame bring the element with this `debug_selector` into view.
    #[cfg(any(test, all(debug_assertions, feature = "test-support")))]
    pub fn reveal_debug_selector(&mut self, selector: &str) {
        self.reveal_next = Some(Reveal::Selector(selector.to_string()));
        self.refresh();
    }

    /// What is seen of the element that was last brought into view: nothing if something that
    /// can't scroll hides it.
    pub fn last_revealed(&self) -> Option<Bounds<Pixels>> {
        let revealed = self.revealed.as_ref()?;
        let window = Bounds::new(Point::default(), self.viewport_size());
        Some(revealed.seen().intersect(&window))
    }

    pub(crate) fn reveals(&self, focus: Option<FocusId>, _selector: Option<&str>) -> bool {
        match &self.revealing {
            Some(Reveal::Focused) => focus.is_some() && focus == self.focus,
            #[cfg(any(test, all(debug_assertions, feature = "test-support")))]
            Some(Reveal::Selector(selector)) => _selector == Some(selector.as_str()),
            None => false,
        }
    }
}

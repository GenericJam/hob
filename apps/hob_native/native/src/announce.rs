//! One-off screen reader announcements (`Hob.Runtime.announce/4`, `Hob.Socket.announce/3`). Each is a
//! live region of its own outside the app's template (a `status` node with the text as its name and
//! value, the politeness as its `live`), drawn invisibly over the window's content. Every
//! announcement is a new node, so the platform adapters (AccessKit's macOS, Windows and AT-SPI ones)
//! announce it as they do a live region that appears with its text, even when it repeats the last
//! one. Those made since a frame are all in the next one; the first after that replaces them.

use crate::gpui;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

/// A window that isn't drawn, as a minimized one, gathers them. Nobody waits to hear more than this.
const MOST: usize = 100;

struct Announcement {
    seq: u64,
    text: String,
    live: gpui::accesskit::Live,
}

#[derive(Default)]
struct Said {
    /// The oldest first.
    announcements: Vec<Announcement>,
    /// Whether they have been in a frame.
    drawn: bool,
}

/// Every window's newest announcements, kept by the runtime.
#[derive(Default)]
pub(crate) struct Announcements {
    windows: Mutex<HashMap<u64, Said>>,
    seq: AtomicU64,
}

impl Announcements {
    /// Has the window say `text` with its next frame: `assertive` interrupts what the screen
    /// reader is saying, else it waits its turn (polite).
    pub(crate) fn announce(&self, window_id: u64, text: String, assertive: bool) {
        let seq = self.seq.fetch_add(1, Ordering::Relaxed) + 1;
        let live = if assertive {
            gpui::accesskit::Live::Assertive
        } else {
            gpui::accesskit::Live::Polite
        };
        if let Ok(mut windows) = self.windows.lock() {
            let said = windows.entry(window_id).or_default();
            if std::mem::take(&mut said.drawn) {
                said.announcements.clear();
            }
            if said.announcements.len() == MOST {
                said.announcements.remove(0);
            }
            said.announcements.push(Announcement { seq, text, live });
        }
    }

    /// The window closed.
    pub(crate) fn forget(&self, window_id: u64) {
        if let Ok(mut windows) = self.windows.lock() {
            windows.remove(&window_id);
        }
    }

    /// The nodes of the window's announcements, if it has made any, for the frame that is drawn.
    pub(crate) fn nodes(&self, window_id: u64) -> Option<gpui::AnyElement> {
        use gpui::{IntoElement, ParentElement, Styled};

        let mut windows = self.windows.lock().ok()?;
        let said = windows.get_mut(&window_id)?;
        said.drawn = true;
        Some(
            gpui::div()
                .absolute()
                .size_0()
                .children(said.announcements.iter().map(node))
                .into_any_element(),
        )
    }
}

fn node(announcement: &Announcement) -> gpui::AnyElement {
    use gpui::{InteractiveElement, IntoElement, StatefulInteractiveElement, Styled};

    let text = announcement.text.clone();
    let live = announcement.live;
    gpui::div()
        .id(("hob-announcement", announcement.seq as usize))
        .absolute()
        .size_0()
        .overflow_hidden()
        .role(gpui::accesskit::Role::Status)
        .aria_label(text.clone())
        // macOS (AccessKit's NSAccessibility adapter) announces a live region's
        // value, Windows and AT-SPI its name.
        .aria_value(text)
        .a11y_synthetic_children(move |builder| builder.parent_node().set_live(live))
        .into_any_element()
}

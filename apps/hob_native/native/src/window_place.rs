//! Where a window is, for a window that has a process (`Hob.WindowPlacement`): told to it as it
//! changes, and given back when the window is opened again.
//!
//! A place is the top-left corner of the window's frame, title bar included, in the points all
//! displays share, and the size of its content. The corner is the frame's because that is what the
//! window systems place: with the content's corner a window would move down by its title bar each
//! time it is opened.
//!
//! Three factors meet here: the display's scale makes pixels of points, and only the platform knows it;
//! the UI scale makes points of a template's lengths, `size` and `min_size` of the options among them; a
//! place has neither in it, it is in points already, so that it stays what it was whatever the two are
//! when the window opens again.

use crate::window_state::{apply, WindowOp};
use crate::{atoms, gpui};
use rustler::{Encoder, Env, NifMap, NifResult, Term};

/// A display, by an ID that is the same after a restart, and the part of it windows can use.
#[derive(Clone, Debug, PartialEq, NifMap)]
pub(crate) struct Display {
    id: String,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    primary: bool,
}

#[derive(Clone, Debug, PartialEq, NifMap)]
pub(crate) struct Place {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    maximized: bool,
    display: Option<Display>,
}

/// Where a window opens. Its size is the one every window is opened with.
#[derive(Clone, Debug, PartialEq, NifMap)]
pub(crate) struct OpensAt {
    x: f64,
    y: f64,
    pub(crate) maximized: bool,
    display: Option<String>,
}

/// The displays there are, the primary one first.
pub(crate) fn displays(cx: &gpui::App) -> Vec<Display> {
    known_displays(cx)
        .into_iter()
        .map(|(_id, display)| display)
        .collect()
}

fn known_displays(cx: &gpui::App) -> Vec<(u64, Display)> {
    let found = cx.displays();
    crate::inspect::displays(cx)
        .into_iter()
        .map(|info| {
            let display = found.iter().find(|found| u64::from(found.id()) == info.id);
            let [x, y, width, height] = usable(cx, &info);
            let id = display
                .and_then(|display| display.uuid().ok())
                // Without one a display is known by its place, as `Hob.WindowPlacement` does too.
                .map_or_else(|| "unnamed".to_string(), |uuid| uuid.to_string());
            (
                info.id,
                Display {
                    id,
                    x,
                    y,
                    width,
                    height,
                    primary: info.primary,
                },
            )
        })
        .collect()
}

/// On X11 GPUI has one display, the whole screen, and doesn't know the work area.
fn usable(cx: &gpui::App, display: &crate::inspect::DisplayInfo) -> [f64; 4] {
    #[cfg(target_os = "linux")]
    if display.primary {
        if let Some((work, _title_bar)) = crate::ui_scale::opening_area(cx, None, 0.0) {
            return work.map(f64::from);
        }
    }
    let _ = cx;
    [0, 1, 2, 3].map(|side| display.visible[side])
}

/// Where the window is now. While it is maximized, in fullscreen or minimized it has the rectangle
/// it returns to: that of `before`. `state` is how it is now.
pub(crate) fn place(
    window: &gpui::Window,
    cx: &gpui::App,
    state: &crate::window_state::WindowState,
    before: Option<&Place>,
) -> Place {
    if let (true, Some(before)) = (
        crate::window_state::has_borrowed_place(window, state),
        before,
    ) {
        // One that is minimized comes back as it was, and not every system says how that was.
        let maximized = state.maximized || (state.minimized == Some(true) && before.maximized);
        return Place {
            maximized,
            ..before.clone()
        };
    }
    let display = known_displays(cx)
        .into_iter()
        .find(|(id, _display)| Some(*id) == state.display)
        .map(|(_id, display)| display);
    let content = window.viewport_size();
    let (x, y) = crate::ui_scale::frame_origin(window).unwrap_or_else(|| {
        let origin = window.bounds().origin;
        (f32::from(origin.x), f32::from(origin.y))
    });
    Place {
        x: f64::from(x),
        y: f64::from(y),
        width: f64::from(f32::from(content.width)),
        height: f64::from(f32::from(content.height)),
        maximized: state.maximized,
        display,
    }
}

/// The place of a window that is about to be put `at` one. It is drawn before that, and one that is
/// maximized at once is never seen where it returns to.
pub(crate) fn opening(
    window: &gpui::Window,
    cx: &gpui::App,
    state: &crate::window_state::WindowState,
    at: &OpensAt,
) -> Place {
    let now = place(window, cx, state, None);
    let display = displays(cx)
        .into_iter()
        .find(|display| Some(&display.id) == at.display.as_ref())
        .or(now.display);
    Place {
        x: at.x,
        y: at.y,
        maximized: at.maximized,
        display,
        ..now
    }
}

/// The display a window opens on, if it is another than the primary one: its size has to fit there.
pub(crate) fn other_display(
    cx: &gpui::App,
    at: &OpensAt,
) -> Option<std::rc::Rc<dyn gpui::PlatformDisplay>> {
    let (id, _display) = known_displays(cx)
        .into_iter()
        .find(|(_id, display)| Some(&display.id) == at.display.as_ref() && !display.primary)?;
    cx.displays()
        .into_iter()
        .find(|display| u64::from(display.id()) == id)
}

/// Puts a window that has just been opened where it was. Where the window system places windows
/// itself (Wayland) it stays there. macOS and Windows move it once the caller's update is over, and
/// one that is maximized before that would be so on the wrong display (`maximize`).
pub(crate) fn put(window: &mut gpui::Window, cx: &mut gpui::App, at: &OpensAt) {
    let display = known_displays(cx)
        .into_iter()
        .find(|(_id, display)| Some(&display.id) == at.display.as_ref())
        .map(|(id, _display)| id);
    let _ = apply(
        window,
        cx,
        WindowOp::Place {
            x: at.x as f32,
            y: at.y as f32,
            display,
        },
    );
}

/// For a window that was maximized, in an update after that of `put`.
pub(crate) fn maximize(window: &mut gpui::Window, cx: &mut gpui::App) {
    let _ = apply(window, cx, WindowOp::Maximize(true));
}

pub(crate) fn encode_window_place_event(env: Env, window_id: u64, place: Place) -> NifResult<Term> {
    Term::map_from_pairs(
        env,
        &[
            (
                atoms::type_atom().encode(env),
                atoms::window_place().encode(env),
            ),
            (atoms::window_id().encode(env), window_id.encode(env)),
            (atoms::value().encode(env), place.encode(env)),
        ],
    )
}

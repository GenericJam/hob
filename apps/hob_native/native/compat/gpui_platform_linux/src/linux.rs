mod dispatcher;
mod display_connection;
// HOB PATCH
#[cfg(any(feature = "wayland", feature = "x11"))]
mod file_list;
mod headless;
mod keyboard;
// HOB PATCH
#[cfg(any(feature = "wayland", feature = "x11"))]
mod open_external;
#[cfg(any(feature = "wayland", feature = "x11"))]
mod path_dialog;
mod platform;
#[cfg(any(feature = "wayland", feature = "x11"))]
mod power;
mod system_notifications;
#[cfg(any(feature = "wayland", feature = "x11"))]
mod text_system;
#[cfg(feature = "wayland")]
mod wayland;
#[cfg(feature = "x11")]
mod x11;

#[cfg(any(feature = "wayland", feature = "x11"))]
mod xdg_desktop_portal;

pub use dispatcher::*;
pub(crate) use display_connection::{Backend, DisplayConnection, select_backend};
pub(crate) use headless::*;
pub(crate) use keyboard::*;
pub(crate) use platform::*;
#[cfg(any(feature = "wayland", feature = "x11"))]
pub(crate) use text_system::*;
#[cfg(feature = "wayland")]
pub(crate) use wayland::*;
#[cfg(feature = "x11")]
pub(crate) use x11::*;
// HOB PATCH: see `x11::draw_if_obscured`.
#[cfg(feature = "x11")]
pub use x11::draw_if_obscured as draw_if_obscured_x11;

// HOB PATCH: the inspector's display scale simulation (`hob_nif`'s
// `window_state.rs`): the windows of whichever client runs take `scale` (`None`: the
// display's again) as if the display's had changed. Call it outside any update of the app.
pub fn simulate_scale_factor(scale: Option<f32>) {
    #[cfg(feature = "x11")]
    x11::simulate_x11_scale_factor(scale);
    #[cfg(feature = "wayland")]
    wayland::simulate_wayland_scale_factor(scale);
    #[cfg(not(any(feature = "x11", feature = "wayland")))]
    let _ = scale;
}

// HOB PATCH: whether the desktop has yet to say if it is dark (`hob_nif`'s `window.rs`).
pub fn appearance_pending() -> bool {
    #[cfg(any(feature = "wayland", feature = "x11"))]
    return xdg_desktop_portal::appearance_pending();
    #[cfg(not(any(feature = "wayland", feature = "x11")))]
    false
}

use std::rc::Rc;

use gpui::WindowingModes;

/// Returns the default platform implementation for the current OS.
///
/// A windowed platform connects to the display server the process environment names, or starts
/// headless when it names none, and can switch between those modes later. A headless platform
/// stays headless.
pub fn current_platform(headless: bool) -> Rc<dyn gpui::Platform> {
    if headless || std::env::var_os("GPUI_HEADLESS").is_some() {
        linux_platform(WindowingModes::HEADLESS)
    } else {
        linux_platform(WindowingModes::all())
    }
}

/// Returns a platform that may switch among `allowed_modes`.
///
/// It starts windowed in the process's own environment, or headless if that names no allowed
/// display server. Set another initial mode with [`gpui::Application::with_windowing`].
pub fn linux_platform(allowed_modes: WindowingModes) -> Rc<dyn gpui::Platform> {
    Rc::new(LinuxPlatform::new(allowed_modes))
}

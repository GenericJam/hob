mod client;
mod clipboard;
mod display;
mod event;
mod window;
// HOB PATCH: files dragged from another program.
mod xdnd;
mod xim_handler;

pub(crate) use client::*;
// HOB PATCH: see `draw_if_obscured`.
pub use client::draw_if_obscured;
// HOB PATCH: see `simulate_scale_factor`.
pub use client::simulate_x11_scale_factor;
pub(crate) use clipboard::wait_for_clipboard_handovers;
pub(crate) use display::*;
pub(crate) use event::*;
pub(crate) use window::*;
pub(crate) use xim_handler::*;

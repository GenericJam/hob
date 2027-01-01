#![cfg(any(target_os = "linux", target_os = "freebsd"))]
mod linux;

pub use linux::{current_platform, linux_platform};
// HOB PATCH: draws an X11 window the server reports fully obscured
// (`hob_nif`'s `covered.rs`).
#[cfg(feature = "x11")]
pub use linux::draw_if_obscured_x11;
// HOB PATCH: the inspector's display scale simulation (`hob_nif`'s
// `window_state.rs`).
pub use linux::simulate_scale_factor;
// HOB PATCH: whether the desktop has yet to say if it is dark (`hob_nif`'s `window.rs`).
pub use linux::appearance_pending;

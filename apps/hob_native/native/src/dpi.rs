//! Windows: the process says that it draws for the scale of each display itself.
//!
//! Windows takes a program that says nothing about it for one that only knows 100 %: it has
//! it draw at that and stretches the picture, which is blurry. A program says it in its
//! manifest; hob runs in `erl.exe`, whose manifest doesn't, so the library does.

use windows::Win32::{
    Foundation::ERROR_INVALID_PARAMETER,
    Graphics::Gdi::HMONITOR,
    UI::HiDpi::{
        GetDpiForMonitor, SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE,
        DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, MDT_EFFECTIVE_DPI,
    },
};

/// Before the first window: later Windows refuses. It also does when the program has said
/// something already (an app packaged with a manifest of its own), and that then stays.
/// Before Windows 10 1703 (Server 2016) there is only the first version, in which Windows
/// doesn't scale the title bar.
pub(crate) fn declare_awareness() {
    // SAFETY: sets a property of the process; takes no pointers.
    let declare = |context| unsafe { SetProcessDpiAwarenessContext(context) };
    if let Err(error) = declare(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) {
        if error.code() == ERROR_INVALID_PARAMETER.to_hresult() {
            let _ = declare(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE);
        }
    }
}

/// The scale of the display GPUI knows as `id`, which is its `HMONITOR`.
pub(crate) fn display_scale(id: u64) -> Option<f32> {
    let monitor = HMONITOR(id as usize as *mut std::ffi::c_void);
    let (mut x, mut y) = (0, 0);
    // SAFETY: Windows answers with an error for a handle that is no monitor's (any more).
    unsafe { GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &mut x, &mut y) }.ok()?;
    (x > 0).then_some(x as f32 / 96.0)
}

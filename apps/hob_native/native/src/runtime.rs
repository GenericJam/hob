use crate::event_queue::EventQueue;
use std::sync::Arc;

#[cfg(feature = "real-gpui")]
use crate::WindowCommand;
#[cfg(feature = "real-gpui")]
use futures::channel::mpsc;
#[cfg(feature = "real-gpui")]
use std::{
    collections::HashMap,
    sync::{
        atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering},
        Mutex, OnceLock,
    },
};

#[cfg(feature = "real-gpui")]
type FocusBinding = (Option<String>, Option<String>);
#[cfg(feature = "real-gpui")]
type FocusBindingKey = (u64, String);

#[cfg(feature = "real-gpui")]
static NEXT_RUNTIME_ID: AtomicU64 = AtomicU64::new(1);
#[cfg(feature = "real-gpui")]
static HOB_COMMANDS: OnceLock<mpsc::UnboundedSender<WindowCommand>> = OnceLock::new();

/// How many names a window keeps in mind as missing. It tells its process of no more.
#[cfg(feature = "real-gpui")]
const MOST_MISSING: usize = 100;

pub(crate) struct RuntimeState {
    pub(crate) events: EventQueue,
    /// The window's ID, if this is the runtime of one window that has a process of its own
    /// (`crate::window_process`). That process is told of its events, and the focus is followed.
    #[cfg(feature = "real-gpui")]
    pub(crate) own_window: Option<u64>,
    #[cfg(feature = "components")]
    component_host: OnceLock<hob_components::host::ComponentHost>,
    #[cfg(feature = "real-gpui")]
    pub(crate) resources: Mutex<HashMap<String, Arc<crate::gpui::RenderImage>>>,
    /// The pictures a window with a process of its own had nothing to show for, by name: each is
    /// told once to each of its processes, the last of which is here (`EventQueue::listener`).
    #[cfg(feature = "real-gpui")]
    missing: Mutex<HashMap<String, u64>>,
    /// Open streamed image resources (`Hob.Stream`), by resource id.
    #[cfg(feature = "real-gpui")]
    pub(crate) streams: Mutex<HashMap<String, Arc<crate::stream::Stream>>>,
    #[cfg(feature = "real-gpui")]
    pub(crate) input_values: Mutex<HashMap<String, String>>,
    /// Each text field's `input_values` key and whether it is masked, by (window, element id).
    #[cfg(feature = "real-gpui")]
    pub(crate) text_fields: Mutex<HashMap<(u64, String), (String, bool)>>,
    #[cfg(feature = "real-gpui")]
    pub(crate) focus_requests: Mutex<HashMap<(u64, String), u64>>,
    #[cfg(feature = "real-gpui")]
    pub(crate) focus_bindings: Mutex<HashMap<FocusBindingKey, FocusBinding>>,
    #[cfg(feature = "real-gpui")]
    pub(crate) focus_observers: Mutex<std::collections::HashSet<(u64, String)>>,
    #[cfg(feature = "real-gpui")]
    pub(crate) focus_handles: Mutex<HashMap<(u64, String), crate::gpui::FocusHandle>>,
    /// Controls made anew while focused whose new focus handle takes the focus over
    /// without a focus event (`install_focus_observers`).
    #[cfg(feature = "real-gpui")]
    pub(crate) refocusing: Mutex<std::collections::HashSet<(u64, String)>>,
    #[cfg(feature = "real-gpui")]
    pub(crate) element_bounds: Mutex<crate::element::event::BoundsCache>,
    #[cfg(feature = "real-gpui")]
    pub(crate) item_drag_hover: Mutex<HashMap<u64, crate::element::item_drag::ItemDragHover>>,
    /// The drop target under the pointer in the mouse move being handled: nested targets
    /// each claim it, innermost last, and it is reported once the move is done.
    #[cfg(feature = "real-gpui")]
    pub(crate) item_drag_pending: Mutex<HashMap<u64, crate::element::item_drag::PendingHover>>,
    /// `phx-pointer` containers whose primary button is down, by (window, id).
    #[cfg(feature = "real-gpui")]
    pub(crate) pointer_held: Mutex<std::collections::HashMap<(u64, String), std::time::Instant>>,
    /// `title` tooltips waiting or shown, by (window, element id).
    #[cfg(feature = "real-gpui")]
    pub(crate) tooltips: crate::element::tooltip::Tooltips,
    /// Each window's latest one-off announcement (`Hob.Runtime.announce/4`).
    #[cfg(feature = "real-gpui")]
    pub(crate) announcements: crate::announce::Announcements,
    /// Layout recording for `Hob.Inspector`.
    #[cfg(feature = "real-gpui")]
    pub(crate) inspector: crate::inspect::Inspector,
    /// Real platform input observed for `Hob.Inspector.record_start`.
    #[cfg(feature = "real-gpui")]
    pub(crate) recorder: crate::record::Recorder,
    /// Each window's recent frame times, for `Hob.Inspector.perf`.
    #[cfg(feature = "real-gpui")]
    pub(crate) frame_times: crate::perf::FrameTimes,
    /// The display's UI scale (`crate::ui_scale`), as `f32` bits.
    #[cfg(feature = "real-gpui")]
    ui_scale: AtomicU32,
}

pub(crate) type SharedRuntime = Arc<RuntimeState>;

impl RuntimeState {
    pub(crate) fn new() -> Self {
        Self {
            events: EventQueue::default(),
            #[cfg(feature = "real-gpui")]
            own_window: None,
            #[cfg(feature = "components")]
            component_host: OnceLock::new(),
            #[cfg(feature = "real-gpui")]
            resources: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            missing: Mutex::default(),
            #[cfg(feature = "real-gpui")]
            streams: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            input_values: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            text_fields: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            focus_requests: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            focus_bindings: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            focus_observers: Mutex::new(std::collections::HashSet::new()),
            #[cfg(feature = "real-gpui")]
            focus_handles: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            refocusing: Mutex::new(std::collections::HashSet::new()),
            #[cfg(feature = "real-gpui")]
            element_bounds: Mutex::new(crate::element::event::BoundsCache::default()),
            #[cfg(feature = "real-gpui")]
            item_drag_hover: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            item_drag_pending: Mutex::new(HashMap::new()),
            #[cfg(feature = "real-gpui")]
            pointer_held: Mutex::new(std::collections::HashMap::new()),
            #[cfg(feature = "real-gpui")]
            tooltips: crate::element::tooltip::Tooltips::default(),
            #[cfg(feature = "real-gpui")]
            announcements: crate::announce::Announcements::default(),
            #[cfg(feature = "real-gpui")]
            inspector: crate::inspect::Inspector::new(),
            #[cfg(feature = "real-gpui")]
            recorder: crate::record::Recorder::new(),
            #[cfg(feature = "real-gpui")]
            frame_times: crate::perf::FrameTimes::default(),
            #[cfg(feature = "real-gpui")]
            ui_scale: AtomicU32::new(crate::ui_scale::DEFAULT.to_bits()),
        }
    }

    #[cfg(feature = "components")]
    pub(crate) fn component_host(self: &Arc<Self>) -> &hob_components::host::ComponentHost {
        self.component_host.get_or_init(|| {
            hob_components::host::ComponentHost::new(Arc::new(
                crate::component_host::NifComponentEventSink::new(self.clone()),
            ))
        })
    }

    /// The display's UI scale: how much bigger than written its templates' lengths are.
    #[cfg(feature = "real-gpui")]
    pub(crate) fn ui_scale(&self) -> f32 {
        f32::from_bits(self.ui_scale.load(Ordering::Relaxed))
    }

    #[cfg(feature = "real-gpui")]
    pub(crate) fn set_ui_scale(&self, scale: f32) {
        self.ui_scale.store(scale.to_bits(), Ordering::Relaxed);
    }

    /// Whether to tell that there is no picture `name`: each time for `Hob.Runtime`, which keeps
    /// the last events, and once for each process of a window that has one.
    #[cfg(feature = "real-gpui")]
    pub(crate) fn is_first_miss(&self, name: &str) -> bool {
        let listener = self.events.listener();
        self.own_window.is_none()
            || self.missing.lock().is_ok_and(|mut missing| {
                if missing.len() >= MOST_MISSING && !missing.contains_key(name) {
                    missing.retain(|_name, told| *told == listener);
                    if missing.len() >= MOST_MISSING {
                        return false;
                    }
                }
                missing.insert(name.to_string(), listener) != Some(listener)
            })
    }

    /// There is a picture `name`. If it goes, that is told again.
    #[cfg(feature = "real-gpui")]
    pub(crate) fn found(&self, name: &str) {
        if let Ok(mut missing) = self.missing.lock() {
            missing.remove(name);
        }
    }
}

pub struct RuntimeResource {
    pub(crate) state: SharedRuntime,
    #[cfg(feature = "real-gpui")]
    pub(crate) id: u64,
    #[cfg(feature = "real-gpui")]
    pub(crate) command_tx: mpsc::UnboundedSender<WindowCommand>,
    #[cfg(feature = "real-gpui")]
    pub(crate) stopped: AtomicBool,
}

#[rustler::resource_impl]
impl rustler::Resource for RuntimeResource {}

impl RuntimeResource {
    #[cfg(feature = "real-gpui")]
    pub(crate) fn new() -> Result<Self, &'static str> {
        Self::with_state(RuntimeState::new())
    }

    /// The runtime of window `id`, whose process is `process`.
    #[cfg(feature = "real-gpui")]
    pub(crate) fn of_window(id: u64, process: rustler::LocalPid) -> Result<Self, &'static str> {
        Self::with_state(RuntimeState {
            events: EventQueue::of_window(process),
            own_window: Some(id),
            ui_scale: AtomicU32::new(crate::ui_scale::of_windows().to_bits()),
            ..RuntimeState::new()
        })
    }

    #[cfg(feature = "real-gpui")]
    fn with_state(state: RuntimeState) -> Result<Self, &'static str> {
        Ok(Self {
            state: Arc::new(state),
            id: NEXT_RUNTIME_ID.fetch_add(1, Ordering::Relaxed),
            command_tx: gpui_command_sender()?,
            stopped: AtomicBool::new(false),
        })
    }

    #[cfg(not(feature = "real-gpui"))]
    pub(crate) fn new() -> Self {
        Self {
            state: Arc::new(RuntimeState::new()),
        }
    }
}

#[cfg(feature = "real-gpui")]
impl Drop for RuntimeResource {
    fn drop(&mut self) {
        // A display gone without stopping its runtime: its streams' decoders end and the
        // handles the app still holds refuse frames.
        crate::stream::close_all(&self.state);
        if !self.stopped.swap(true, Ordering::AcqRel) {
            let _ = self
                .command_tx
                .unbounded_send(WindowCommand::ShutdownRuntime {
                    runtime_id: self.id,
                    reply: None,
                });
        }
    }
}

/// Where GPUI's commands go, if it has been started.
#[cfg(feature = "real-gpui")]
pub(crate) fn running_gpui() -> Option<&'static mpsc::UnboundedSender<WindowCommand>> {
    HOB_COMMANDS.get()
}

#[cfg(feature = "real-gpui")]
pub(crate) fn gpui_command_sender() -> Result<mpsc::UnboundedSender<WindowCommand>, &'static str> {
    if let Some(sender) = HOB_COMMANDS.get() {
        return if sender.is_closed() {
            Err("hob_runtime_stopped")
        } else {
            Ok(sender.clone())
        };
    }

    let (sender, receiver) = mpsc::unbounded();

    match HOB_COMMANDS.set(sender.clone()) {
        Ok(()) => {
            crate::host::start(receiver, sender.clone())?;
            Ok(sender)
        }
        Err(_sender) => HOB_COMMANDS
            .get()
            .filter(|sender| !sender.is_closed())
            .cloned()
            .ok_or("hob_runtime_start_failed"),
    }
}

/// How long a halting VM waits for GPUI to stop before it exits anyway.
#[cfg(all(feature = "real-gpui", unix))]
const SHUTDOWN_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(5);

/// Ends the GPUI application, if it started: closes every window, ends its loop and waits
/// up to `timeout` for its thread to finish. `None` when GPUI never started, otherwise
/// whether it stopped in time.
#[cfg(feature = "real-gpui")]
// Windows halts without it (`stop_gpui_on_halt`).
#[cfg_attr(not(unix), allow(dead_code))]
pub(crate) fn shutdown_gpui(timeout: std::time::Duration) -> Option<bool> {
    let sender = HOB_COMMANDS.get()?;
    // Refused when the loop already ended; the wait below still sees it stopped.
    let _ = sender.unbounded_send(WindowCommand::Quit);
    Some(crate::host::await_stopped(timeout))
}

/// Stops GPUI (`shutdown_gpui`) when the VM halts with flushing (`System.stop/1`,
/// `System.halt/1`, the end of `mix test`), before its C exit handlers run: GPUI's thread
/// rendering while a graphics driver's exit handlers tear it down crashed the exit
/// (`segfault at 64` in hob-application). `ERL_NIF_OPT_ON_HALT` (OTP 26) can only be set
/// while the library loads.
///
/// A GPUI still running when the wait ends is reported on stderr; with `HOB_TRACE_HALT=1`
/// so is a GPUI that stopped, once its thread has finished.
///
/// Not on Windows: there the process exit ends GPUI's thread before any library's exit
/// handlers run, and the option isn't reachable (Rustler resolves NIF functions from a table
/// that stops at its NIF version).
#[cfg(all(feature = "real-gpui", unix))]
pub(crate) fn stop_gpui_on_halt(env: rustler::Env) {
    use std::ffi::{c_int, c_void};

    /// `ERL_NIF_OPT_ON_HALT`.
    const ON_HALT: c_int = 2;
    // Variadic: the option's argument follows it.
    type SetOption = unsafe extern "C" fn(*mut rustler::sys::ErlNifEnv, c_int, ...) -> c_int;
    type OnHalt = unsafe extern "C" fn(*mut c_void);

    unsafe extern "C" fn on_halt(_private_data: *mut c_void) {
        let started = std::time::Instant::now();
        let trace = std::env::var_os("HOB_TRACE_HALT").is_some_and(|value| value == "1");
        match shutdown_gpui(SHUTDOWN_TIMEOUT) {
            Some(false) => eprintln!(
                "hob: the application or its thread was still running {} s after the VM began halting",
                SHUTDOWN_TIMEOUT.as_secs()
            ),
            Some(true) if trace => eprintln!(
                "hob: the application stopped and its thread finished {} ms after the VM began halting",
                started.elapsed().as_millis()
            ),
            Some(true) | None => {}
        }
    }

    let symbol = unsafe { libc::dlsym(libc::RTLD_DEFAULT, c"enif_set_option".as_ptr()) };
    if symbol.is_null() {
        return;
    }
    let set_option = unsafe { std::mem::transmute::<*mut c_void, SetOption>(symbol) };
    unsafe { set_option(env.as_c_arg(), ON_HALT, on_halt as OnHalt) };
}

#[cfg(not(all(feature = "real-gpui", unix)))]
pub(crate) fn stop_gpui_on_halt(_env: rustler::Env) {}

#[cfg(all(test, feature = "real-gpui"))]
mod tests {
    use super::*;

    #[test]
    fn dropping_runtime_requests_non_blocking_shutdown() {
        let (command_tx, mut commands) = mpsc::unbounded();
        let runtime = RuntimeResource {
            state: Arc::new(RuntimeState::new()),
            id: 42,
            command_tx,
            stopped: AtomicBool::new(false),
        };

        drop(runtime);

        match commands
            .try_recv()
            .expect("shutdown command should be queued")
        {
            WindowCommand::ShutdownRuntime {
                runtime_id: 42,
                reply: None,
            } => {}
            _other => panic!("unexpected runtime drop command"),
        }
    }
}

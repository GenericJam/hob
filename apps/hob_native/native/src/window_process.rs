//! Windows with a process of their own: the native side of the behaviour `Hob.Native`
//! (`Hob.Native.GPUI`). Its docs are the contract; this is how it is kept.
//!
//! Each open window has a runtime to itself (`RuntimeState`), with a queue of its own
//! (`crate::event_queue`), so everything that draws a window and sends its events is the code
//! the old path uses. What differs hangs on `RuntimeState::notice`: with one, its process is
//! told of waiting events, and the focus is followed.
//!
//! `WINDOWS` says which IDs are open and whose they are. The thread that draws never takes its
//! lock, and no call holds it while it waits or decodes a tree.
//!
//! A NIF runs on after its process was killed, and the window may be opened again meanwhile.
//! So a call looks its window up once and then works on that one: once closed, it takes no
//! tree and no event, whatever has its ID by then.

use crate::event_queue::Closed;
use crate::window::{SharedWindow, WindowCommandReply, WindowState};
use crate::*;
use rustler::{Error, LocalPid, OwnedEnv};
use std::collections::HashMap;
use std::sync::{
    atomic::{AtomicU64, Ordering},
    mpsc::RecvTimeoutError,
    Mutex, MutexGuard, PoisonError,
};

/// Where the events of a window go: its process is sent `{:hob_events, window_id}`.
#[derive(Clone, Copy)]
pub(crate) struct Notice {
    process: LocalPid,
    window_id: u64,
}

impl Notice {
    /// Only from the thread that draws: `send_and_clear` panics on a thread of the BEAM. A
    /// process that is gone needs no notice.
    pub(crate) fn send(&self) {
        let _ = OwnedEnv::new().send_and_clear(&self.process, |env| self.message(env));
    }

    /// From a NIF, whose environment is `env`.
    pub(crate) fn send_from(&self, env: Env) {
        let _ = env.send(&self.process, self.message(env));
    }

    fn message<'a>(&self, env: Env<'a>) -> Term<'a> {
        (atoms::hob_events(), self.window_id).encode(env)
    }
}

struct ProcessWindow {
    id: u64,
    process: LocalPid,
    runtime: ResourceArc<RuntimeResource>,
    state: SharedWindow,
    /// Ends the wait of the `open` that made the window.
    opened: WindowCommandReply,
}

static WINDOWS: Mutex<Option<HashMap<u64, Arc<ProcessWindow>>>> = Mutex::new(None);

/// Events that nobody will see, because their window closed before they were drained.
static DROPPED: AtomicU64 = AtomicU64::new(0);

/// How long a window may take to open. Software rendering can take long over the first.
const OPEN_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(30);

type Windows = HashMap<u64, Arc<ProcessWindow>>;

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

fn with_windows<T>(work: impl FnOnce(&mut Windows) -> T) -> T {
    work(lock(&WINDOWS).get_or_insert_default())
}

pub(crate) fn count_dropped(events: usize) {
    DROPPED.fetch_add(events as u64, Ordering::Relaxed);
}

fn unknown_window() -> Error {
    Error::Term(Box::new(atoms::unknown_window()))
}

/// The open window `id`, whoever asks.
fn find(id: u64) -> NifResult<Arc<ProcessWindow>> {
    with_windows(|windows| windows.get(&id).cloned())
        .filter(|window| window.is_open())
        .ok_or_else(unknown_window)
}

/// The open window `id`, if the calling process is the one it belongs to.
fn own(env: Env, id: u64) -> NifResult<Arc<ProcessWindow>> {
    find(id).and_then(|window| {
        if window.process == env.pid() {
            Ok(window)
        } else {
            Err(unknown_window())
        }
    })
}

/// A tree that can't be read is an answer, not a crash: a crash would cost the window its state.
fn readable<T>(result: NifResult<T>) -> NifResult<T> {
    result.map_err(|error| match error {
        Error::Term(_) => error,
        _other => Error::Term(Box::new(atoms::invalid_tree())),
    })
}

impl ProcessWindow {
    fn is_open(&self) -> bool {
        !self.runtime.state.events.is_closed()
    }

    fn command(&self, command: WindowCommand) -> NifResult<()> {
        self.runtime
            .command_tx
            .unbounded_send(command)
            .map_err(|_| Error::Term(Box::new("hob_runtime_stopped")))
    }

    /// Ends the window. The queue is what says so: from here on no call finds the window, and no
    /// event gets in. Returns how many events were still waiting.
    fn close(&self) -> Result<usize, Closed> {
        let waiting = self.runtime.state.events.close()?;
        count_dropped(waiting);
        // Closed here, so the runtime has nothing left to stop once the last call lets go of it.
        self.runtime.stopped.store(true, Ordering::Release);
        // Refused only by a GPUI that has stopped, and its windows with it.
        let _ = self.command(WindowCommand::Close {
            runtime_id: self.runtime.id,
            window_id: self.id,
            reply: self.opened.clone(),
        });
        let _ = self.opened.try_send(Err("closed".to_string()));
        Ok(waiting)
    }
}

/// Opens a window for the calling process and waits until it is there: on a dirty IO scheduler.
pub(crate) fn window_process_open_impl<'a>(env: Env<'a>, window: Term<'a>) -> NifResult<Term<'a>> {
    let config = readable(window.decode::<Decoded>().and_then(normalize))?;
    let id = config.id;
    let process = env.pid();
    let runtime = RuntimeResource::of_window(Notice {
        process,
        window_id: id,
    })
    .map_err(|reason| Error::Term(Box::new(reason)))?;
    let tree = readable(ui_scale::decoding(runtime.state.ui_scale(), || {
        decode_tree(config.tree)
    }))?;
    let state =
        Arc::new(WindowState::new(tree, Vec::new()).with_release_focus(config.release_focus));
    // Room for every answer: the window's, its closing's, and that of the call that closes it.
    let (opened, answer) = std::sync::mpsc::sync_channel(3);
    let command = open_command(&runtime, config, state.clone(), opened.clone());
    let window = Arc::new(ProcessWindow {
        id,
        process,
        runtime: ResourceArc::new(runtime),
        state,
        opened,
    });

    // One step: whoever closes the window of a process that was killed does it after the kill,
    // so it either finds the window here, or the process is found dead here. And the command to
    // close it comes after the one to open it.
    with_windows(|windows| {
        if !process.is_alive(env) {
            return Err(Error::Term(Box::new(atoms::notify_is_dead())));
        }
        if windows.get(&id).is_some_and(|window| window.is_open()) {
            return Err(Error::Term(Box::new(atoms::already_open())));
        }
        window.command(command)?;
        windows.insert(id, window.clone());
        Ok(())
    })?;

    let reason = match answer.recv_timeout(OPEN_TIMEOUT) {
        Ok(Ok(())) => return Ok(atoms::ok().encode(env)),
        Ok(Err(reason)) => reason,
        Err(RecvTimeoutError::Timeout) => "hob_command_timeout".to_string(),
        Err(RecvTimeoutError::Disconnected) => "hob_runtime_stopped".to_string(),
    };
    // After an error there is no window, not even one that would still come.
    let _ = window.close();
    forget(&window);
    Err(Error::Term(Box::new(reason)))
}

/// Takes the window out of `WINDOWS`, unless its ID is another's by now.
fn forget(window: &Arc<ProcessWindow>) {
    with_windows(|windows| {
        if windows
            .get(&window.id)
            .is_some_and(|current| Arc::ptr_eq(current, window))
        {
            windows.remove(&window.id);
        }
    });
}

/// Gives the window a new tree: on a dirty CPU scheduler, for the decoding.
pub(crate) fn window_process_update_impl<'a>(
    env: Env<'a>,
    id: u64,
    tree: Term<'a>,
) -> NifResult<Term<'a>> {
    let window = own(env, id)?;
    let runtime = &window.runtime.state;
    // Before the decoding: the tree was drawn after the events drained up to this call.
    let drained = runtime.events.drained();
    let tree = readable(ui_scale::decoding(runtime.ui_scale(), || decode_tree(tree)))?;
    if !window.is_open() {
        return Err(unknown_window());
    }
    window
        .state
        .replace_tree(tree, drained)
        .ok_or_else(|| Error::Term(Box::new("runtime_lock_failed")))?;
    if window.state.ask_for_redraw() {
        window.command(WindowCommand::Redraw {
            runtime_id: window.runtime.id,
            window_id: id,
        })?;
    }
    Ok(atoms::ok().encode(env))
}

/// Takes the window's events, as the maps the old path sends (`encode_native_event`).
pub(crate) fn window_process_drain_impl(env: Env, id: u64) -> NifResult<Term> {
    let events = own(env, id)?
        .runtime
        .state
        .events
        .drain()
        .map_err(|Closed| unknown_window())?;
    let events = events
        .into_iter()
        .map(|event| encode_native_event(env, event))
        .collect::<NifResult<Vec<Term>>>()?;
    Ok((atoms::ok(), events).encode(env))
}

/// Asks for the focus. The system may refuse, and nothing tells of that.
pub(crate) fn window_process_focus_impl(env: Env, id: u64) -> NifResult<Term> {
    let window = find(id)?;
    window.command(WindowCommand::Activate {
        runtime_id: window.runtime.id,
        window_id: id,
        focus: true,
        reply: nobody(),
    })?;
    Ok(atoms::ok().encode(env))
}

/// Closes the window and says how many of its events nobody saw.
pub(crate) fn window_process_close_impl(env: Env, id: u64) -> NifResult<Term> {
    let window = with_windows(|windows| windows.remove(&id)).ok_or_else(unknown_window)?;
    let waiting = window.close().map_err(|Closed| unknown_window())?;
    Ok((atoms::ok(), waiting as u64).encode(env))
}

/// The runtime of an open window, for the calls that look at one (`inspect_layout`,
/// `capture_window`, `frame_token`).
pub(crate) fn window_process_runtime_impl(env: Env, id: u64) -> NifResult<Term> {
    Ok((atoms::ok(), find(id)?.runtime.clone()).encode(env))
}

pub(crate) fn window_process_dropped_impl(env: Env) -> NifResult<Term> {
    Ok((atoms::ok(), DROPPED.load(Ordering::Relaxed)).encode(env))
}

/// For a command whose answer nobody waits for.
fn nobody() -> WindowCommandReply {
    std::sync::mpsc::sync_channel(1).0
}

struct Follower {
    process: Option<LocalPid>,
    /// The window it was last told of.
    focused: Option<u64>,
    /// That window has closed. Its ID may be another's by the time that one gets the focus.
    closed: bool,
}

static FOLLOWER: Mutex<Follower> = Mutex::new(Follower {
    process: None,
    focused: None,
    closed: false,
});

/// From now on `process` is told which window has the focus.
pub(crate) fn window_process_follow_focus_impl<'a>(
    env: Env<'a>,
    process: Term<'a>,
) -> NifResult<Term<'a>> {
    lock(&FOLLOWER).process = Some(process.decode::<LocalPid>()?);
    Ok(atoms::ok().encode(env))
}

/// Whether the follower thinks that one of the windows has the focus.
pub(crate) fn focus_is_told() -> bool {
    lock(&FOLLOWER).focused.is_some()
}

/// Window `id` is gone, and with it the focus it may have had.
pub(crate) fn focused_window_closed(id: u64) {
    let mut follower = lock(&FOLLOWER);
    follower.closed |= follower.focused == Some(id);
}

/// Tells the follower that `focused` has the focus, unless it knows. From the thread that draws.
pub(crate) fn tell_focus(focused: Option<u64>) {
    let mut follower = lock(&FOLLOWER);
    if follower.focused == focused && !follower.closed {
        return;
    }
    follower.focused = focused;
    follower.closed = false;
    if let Some(process) = follower.process {
        let _ = OwnedEnv::new()
            .send_and_clear(&process, |env| (atoms::hob_focus(), focused).encode(env));
    }
}

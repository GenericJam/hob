//! Windows with a process of their own: the native side of the behaviour `Hob.Native`
//! (`Hob.Native.GPUI`). Its docs are the contract; this is how it is kept.
//!
//! Each open window has a runtime to itself (`RuntimeState`), with a queue of its own
//! (`crate::event_queue`), so everything that draws a window and sends its events is the code
//! the old path uses. What differs hangs on `RuntimeState::own_window`: with one, its process is
//! told of waiting events, and the focus is followed.
//!
//! `WINDOWS` says which IDs are open and whose they are. The thread that draws never takes its
//! lock, and no call holds it while it waits or decodes a tree.
//!
//! A window outlives its process. `window_process_keep_impl` takes it from the dead one, and the
//! next process to open the same ID gets it, with everything that is native in it: its place, its
//! focus, the caret in a text field.
//!
//! A NIF runs on after its process was killed, and the window may be closed or have another
//! process by then. So a call looks its window up once and then works on that one. Once closed it
//! takes no tree and no event, whatever has its ID by then, and a tree is only taken from the
//! process that has the window (`WindowState::replace_frame`).

use crate::event_queue::{Closed, Pushed, Told};
use crate::menus::Menu;
use crate::runtime::RuntimeState;
use crate::window::{CommandBinding, SharedWindow, WindowCommandReply, WindowState};
use crate::window_place::OpensAt;
use crate::*;
use rustler::{Error, LocalPid, OwnedEnv};
use std::collections::HashMap;
use std::sync::{
    atomic::{AtomicU64, Ordering},
    Mutex, MutexGuard, PoisonError,
};

/// What a process is told about window `window_id`: `{:hob_events, window_id}` or
/// `{:hob_close_request, window_id}`.
pub(crate) struct Notice {
    process: LocalPid,
    told: Told,
    window_id: u64,
}

impl Notice {
    /// What has to be told after an event was queued in `runtime`, if anything.
    pub(crate) fn of(runtime: &RuntimeState, pushed: &Pushed) -> Option<Self> {
        let (process, told) = pushed.tell?;
        Some(Self {
            process,
            told,
            window_id: runtime.own_window?,
        })
    }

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
        let told = match self.told {
            Told::Events => atoms::hob_events(),
            Told::CloseRequest => atoms::hob_close_request(),
        };
        (told, self.window_id).encode(env)
    }
}

#[derive(Clone)]
struct ProcessWindow {
    id: u64,
    /// None while the window is kept for its next process.
    process: Option<LocalPid>,
    /// Which of the window's processes that is (`WindowState::next_owner`).
    owner: u64,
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

/// How long a window waits for the system's text size before it opens without.
const TEXT_SCALE_TIMEOUT: std::time::Duration = std::time::Duration::from_millis(500);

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
        if window.process == Some(env.pid()) {
            Ok(window)
        } else {
            Err(unknown_window())
        }
    })
}

/// What `Hob.Native.GPUI.Shortcuts` makes of the shortcuts of a frame, a tag's string first.
fn shortcuts(described: Vec<(String, String, bool, bool)>) -> NifResult<Vec<CommandBinding>> {
    described
        .into_iter()
        .map(|(tag, shortcut, window_priority, repeat)| {
            CommandBinding::tagged(tag, &shortcut)
                .map(|command| {
                    command
                        .with_window_priority(window_priority)
                        .with_repeat(repeat)
                })
                .map_err(|_error| Error::Term(Box::new(atoms::invalid_shortcut())))
        })
        .collect()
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

    /// Has the newest tree drawn, unless that is asked for already.
    fn redraw(&self) -> NifResult<()> {
        if self.state.ask_for_redraw() {
            self.command(WindowCommand::Redraw {
                runtime_id: self.runtime.id,
                window_id: self.id,
            })?;
        }
        Ok(())
    }

    /// Has the window drawn at another UI scale. Its process is told, and gives it its tree again:
    /// lengths are scaled as a tree is read. `env` is a NIF's, and none on a thread of our own.
    fn scale(&self, scale: f32, env: Option<Env>) {
        let runtime = &self.runtime.state;
        runtime.set_ui_scale(scale);
        let _ = self.command(WindowCommand::UiScale {
            runtime_id: self.runtime.id,
            reply: nobody(),
        });
        let event = NativeEvent::UiScale {
            window_id: self.id,
            scale: f64::from(scale),
        };
        let notice = queue_event(runtime, event)
            .ok()
            .and_then(|pushed| Notice::of(runtime, &pushed));
        match (notice, env) {
            (Some(notice), Some(env)) => notice.send_from(env),
            (Some(notice), None) => notice.send(),
            (None, _) => {}
        }
    }

    /// Ends the window. The queue is what says so: from here on no call finds the window, and no
    /// event gets in. Returns how many events were still waiting, and whose window it was.
    fn close(&self) -> Result<(usize, Option<LocalPid>), Closed> {
        let (waiting, process) = self.runtime.state.events.close()?;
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
        Ok((waiting, process))
    }
}

/// Opens a window for the calling process and waits until it is there, or gives it the one that
/// is kept for it: on a dirty IO scheduler.
pub(crate) fn window_process_open_impl<'a>(
    env: Env<'a>,
    window: Term<'a>,
    place: Term<'a>,
    menus: Term<'a>,
) -> NifResult<Term<'a>> {
    let menus = menus.decode::<Vec<Menu>>()?;
    let place = place.decode::<Option<OpensAt>>()?;
    let mut config = readable(window.decode::<Decoded>().and_then(normalize))?;
    let commands = shortcuts(std::mem::take(&mut config.commands))?;
    let kept = find(config.id)
        .ok()
        .filter(|window| window.process.is_none());
    match kept {
        Some(window) => take_over(env, &window, config.tree, commands, menus),
        None => open(env, config, commands, menus, place),
    }
}

/// Gives the calling process a window whose process has died. Its first tree is drawn after
/// everything the user did before: nobody will answer that any more.
fn take_over<'a>(
    env: Env<'a>,
    kept: &Arc<ProcessWindow>,
    tree: Term<'a>,
    commands: Vec<CommandBinding>,
    menus: Vec<Menu>,
) -> NifResult<Term<'a>> {
    let runtime = &kept.runtime.state;
    let scale = runtime.ui_scale();
    let tree = readable(ui_scale::decoding(scale, || decode_tree(tree)))?;
    let window = Arc::new(ProcessWindow {
        process: Some(alive(env)?),
        ..(**kept).clone()
    });

    with_windows(|windows| {
        let process = alive(env)?;
        // It may have been closed, or its keeper may have taken it back.
        if !windows
            .get(&kept.id)
            .is_some_and(|current| Arc::ptr_eq(current, kept))
        {
            return Err(unknown_window());
        }
        let generation = kept
            .state
            .replace_frame(
                kept.owner,
                tree,
                Some((commands, menus)),
                runtime.events.drained(),
            )
            .ok_or_else(unknown_window)?;
        runtime
            .events
            .take_over(process, generation)
            .map_err(|Closed| unknown_window())?;
        windows.insert(kept.id, window.clone());
        // It changed since the tree was read, when there was no process to tell.
        if runtime.ui_scale() != scale {
            window.scale(runtime.ui_scale(), Some(env));
        }
        Ok(())
    })?;
    window.redraw()?;
    Ok(atoms::ok().encode(env))
}

/// The calling process, unless it has been killed.
fn alive(env: Env) -> NifResult<LocalPid> {
    let process = env.pid();
    if process.is_alive(env) {
        Ok(process)
    } else {
        Err(Error::Term(Box::new(atoms::notify_is_dead())))
    }
}

fn open<'a>(
    env: Env<'a>,
    config: Config<'a>,
    commands: Vec<CommandBinding>,
    menus: Vec<Menu>,
    place: Option<OpensAt>,
) -> NifResult<Term<'a>> {
    system_text_scale::await_first_answer(TEXT_SCALE_TIMEOUT);
    let id = config.id;
    let runtime = RuntimeResource::of_window(id, env.pid())
        .map_err(|reason| Error::Term(Box::new(reason)))?;
    let tree = readable(ui_scale::decoding(runtime.state.ui_scale(), || {
        decode_tree(config.tree)
    }))?;
    let state = Arc::new(
        WindowState::new(tree, commands)
            .with_release_focus(config.release_focus)
            .telling_overflow(config.overflow)
            .with_menus(menus)
            .opening_at(place),
    );
    // Room for every answer: the window's, its closing's, and that of the call that closes it.
    let (opened, answer) = std::sync::mpsc::sync_channel(3);
    let command = open_command(&runtime, config, state.clone(), opened.clone());
    let window = Arc::new(ProcessWindow {
        id,
        process: Some(env.pid()),
        owner: 0,
        runtime: ResourceArc::new(runtime),
        state,
        opened,
    });

    // One step: whoever closes the window of a process that was killed does it after the kill,
    // so it either finds the window here, or the process is found dead here. And the command to
    // close it comes after the one to open it.
    with_windows(|windows| {
        alive(env)?;
        if windows.get(&id).is_some_and(|window| window.is_open()) {
            return Err(Error::Term(Box::new(atoms::already_open())));
        }
        window.command(command)?;
        windows.insert(id, window.clone());
        // It changed since the tree was read.
        if window.runtime.state.ui_scale() != ui_scale::of_windows() {
            window.scale(ui_scale::of_windows(), Some(env));
        }
        Ok(())
    })?;

    let reason = match answer.recv_timeout(OPEN_TIMEOUT) {
        Ok(Ok(())) => return Ok(atoms::ok().encode(env)),
        Ok(Err(reason)) => reason,
        Err(_no_answer) => "hob_command_timeout".to_string(),
    };
    // After an error there is no window, not even one that would still come. If this process was
    // killed, the next one may have taken it over already, and has to look.
    if let Ok((_waiting, Some(process))) = window.close() {
        if process != env.pid() {
            let notice = Notice {
                process,
                told: Told::Events,
                window_id: id,
            };
            // Not from here: the BEAM sends nothing for a process that is dead.
            std::thread::spawn(move || notice.send());
        }
    }
    forget(id, &window.runtime);
    Err(Error::Term(Box::new(reason)))
}

/// The displays there are. It starts GPUI, as the first window would: on a dirty IO scheduler.
pub(crate) fn window_process_displays_impl(env: Env) -> NifResult<Term> {
    let failed = |reason: &str| Error::Term(Box::new(reason.to_string()));
    let (reply, answer) = std::sync::mpsc::sync_channel(1);
    crate::runtime::gpui_command_sender()
        .map_err(failed)?
        .unbounded_send(WindowCommand::Displays { reply })
        .map_err(|_| failed("hob_runtime_stopped"))?;
    let displays = answer
        .recv_timeout(OPEN_TIMEOUT)
        .map_err(|_| failed("hob_command_timeout"))?;
    Ok((atoms::ok(), displays).encode(env))
}

/// Takes window `id` out of `WINDOWS`, unless its ID is another window's by now.
fn forget(id: u64, runtime: &ResourceArc<RuntimeResource>) {
    with_windows(|windows| {
        if windows
            .get(&id)
            .is_some_and(|current| current.runtime.id == runtime.id)
        {
            windows.remove(&id);
        }
    });
}

/// Gives the window a new tree and new shortcuts: on a dirty CPU scheduler, for the decoding.
pub(crate) fn window_process_update_impl<'a>(
    env: Env<'a>,
    id: u64,
    tree: Term<'a>,
    commands: Vec<(String, String, bool, bool)>,
    menus: Term<'a>,
) -> NifResult<Term<'a>> {
    let window = own(env, id)?;
    let menus = menus.decode::<Vec<Menu>>()?;
    let commands = shortcuts(commands)?;
    let runtime = &window.runtime.state;
    // Before the decoding: the tree was drawn after the events drained up to this call.
    let drained = runtime.events.drained();
    let tree = readable(ui_scale::decoding(runtime.ui_scale(), || decode_tree(tree)))?;
    if !window.is_open() {
        return Err(unknown_window());
    }
    // None as well if the window is another process's by now.
    window
        .state
        .replace_frame(window.owner, tree, Some((commands, menus)), drained)
        .ok_or_else(unknown_window)?;
    window.redraw()?;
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

/// Gives an element of the window the focus once the newest tree is drawn. If it isn't there by then
/// the window is told.
pub(crate) fn window_process_focus_element_impl(
    env: Env,
    window_id: u64,
    id: String,
) -> NifResult<Term> {
    let window = own(env, window_id)?;
    window.command(WindowCommand::FocusElement {
        runtime_id: window.runtime.id,
        window_id,
        id,
    })?;
    Ok(atoms::ok().encode(env))
}

/// Shows a dialog for files. The answer is an event.
pub(crate) fn window_process_ask_for_paths_impl<'a>(
    env: Env<'a>,
    window_id: u64,
    request: Term<'a>,
) -> NifResult<Term<'a>> {
    let asked = request.decode::<crate::file_dialogs::Request>()?.asked();
    let window = own(env, window_id)?;
    window.command(WindowCommand::AskForPaths {
        runtime_id: window.runtime.id,
        window_id,
        asker: env.pid(),
        asked,
    })?;
    Ok(atoms::ok().encode(env))
}

/// Has the system open a link or a file, or show one. The answer is an event.
pub(crate) fn window_process_open_external_impl<'a>(
    env: Env<'a>,
    window_id: u64,
    request: Term<'a>,
) -> NifResult<Term<'a>> {
    let asked = request.decode::<crate::external::Request>()?.asked()?;
    let window = own(env, window_id)?;
    window.command(WindowCommand::OpenExternal {
        runtime_id: window.runtime.id,
        window_id,
        asker: env.pid(),
        asked,
    })?;
    Ok(atoms::ok().encode(env))
}

/// Has screen readers say a text (`crate::announce`).
pub(crate) fn window_process_announce_impl(
    env: Env,
    window_id: u64,
    text: String,
    assertive: bool,
) -> NifResult<Term> {
    let window = own(env, window_id)?;
    window.command(WindowCommand::Announce {
        runtime_id: window.runtime.id,
        window_id,
        text,
        assertive,
        reply: nobody(),
    })?;
    Ok(atoms::ok().encode(env))
}

/// Asks the user whether to close a window whose process doesn't answer, or takes the question away
/// (`crate::unanswered`). Whoever calls.
pub(crate) fn window_process_question_impl<'a>(
    env: Env<'a>,
    window_id: u64,
    texts: Term<'a>,
) -> NifResult<Term<'a>> {
    let texts = texts.decode::<Option<crate::unanswered::Texts>>()?;
    let window = find(window_id)?;
    window.command(WindowCommand::Question {
        runtime_id: window.runtime.id,
        window_id,
        texts,
    })?;
    Ok(atoms::ok().encode(env))
}

/// Keeps the window of a process that has died for the next one. The calling process is told if
/// the user asks to close it until then.
pub(crate) fn window_process_keep_impl(env: Env, id: u64) -> NifResult<Term> {
    let keeper = env.pid();
    let kept = with_windows(|windows| {
        let window = windows
            .get(&id)
            .filter(|window| window.is_open())
            .ok_or_else(unknown_window)?;
        if window.process.is_some_and(|process| process.is_alive(env)) {
            return Err(Error::Term(Box::new(atoms::process_is_alive())));
        }
        let kept = window
            .runtime
            .state
            .events
            .keep(keeper)
            .map_err(|Closed| unknown_window())?;
        let window = ProcessWindow {
            process: None,
            owner: window.state.next_owner(),
            ..(**window).clone()
        };
        windows.insert(id, Arc::new(window));
        Ok(kept)
    })?;
    count_dropped(kept.dropped);
    if kept.close_requested {
        let told = Told::CloseRequest;
        Notice {
            process: keeper,
            told,
            window_id: id,
        }
        .send_from(env);
    }
    Ok(atoms::ok().encode(env))
}

/// The UI scale of every window that has a process, now open or later: `action` is "set" with
/// `scale`, 0 to follow the system's text size, or "read". Returns the scale they have now, and
/// whether it follows the system's.
pub(crate) fn window_process_ui_scale_impl(
    env: Env,
    action: String,
    scale: f64,
) -> NifResult<Term> {
    if action == "read" {
        system_text_scale::await_first_answer(TEXT_SCALE_TIMEOUT);
    } else if action != "set" {
        return Err(Error::BadArg);
    } else if scale == 0.0 {
        system_text_scale::windows_follow(true);
    } else if ui_scale::OF_WINDOWS_RANGE.contains(&scale) {
        system_text_scale::windows_follow(false);
        scale_windows(scale as f32, Some(env));
    } else {
        return Err(Error::Term(Box::new(atoms::invalid_ui_scale())));
    }
    let now = f64::from(ui_scale::of_windows());
    Ok((atoms::ok(), (now, system_text_scale::windows_follow_it())).encode(env))
}

/// Gives every window that has a process the UI scale `scale`. `env` is a NIF's, and none on a
/// thread of our own. The lock is held until each has it: it is what orders two changes, and without
/// it the older one could come last. So nothing in `ProcessWindow::scale` may take it.
pub(crate) fn scale_windows(scale: f32, env: Option<Env>) {
    with_windows(|windows| {
        if ui_scale::set_of_windows(scale) {
            for window in windows.values().filter(|window| window.is_open()) {
                window.scale(scale, env);
            }
        }
    });
}

/// Closes the window and says how many of its events nobody saw.
pub(crate) fn window_process_close_impl(env: Env, id: u64) -> NifResult<Term> {
    let window = with_windows(|windows| windows.remove(&id)).ok_or_else(unknown_window)?;
    let (waiting, _process) = window.close().map_err(|Closed| unknown_window())?;
    Ok((atoms::ok(), waiting as u64).encode(env))
}

/// The runtime of an open window, for the calls that look at one (`inspect_layout`,
/// `capture_window`, `frame_token`).
pub(crate) fn window_process_runtime_impl(env: Env, id: u64) -> NifResult<Term> {
    Ok((atoms::ok(), find(id)?.runtime.clone()).encode(env))
}

/// The number of the window's newest tree. The layout of a frame has that of the tree it drew.
pub(crate) fn window_process_generation_impl(env: Env, id: u64) -> NifResult<Term> {
    Ok((atoms::ok(), find(id)?.state.tree_generation()).encode(env))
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
    /// How often the focus has moved.
    moves: u64,
}

static FOLLOWER: Mutex<Follower> = Mutex::new(Follower {
    process: None,
    focused: None,
    closed: false,
    moves: 0,
});

/// From now on `process` is told which window has the focus. It starts without windows: those
/// without a process that an earlier one left behind are closed, or nobody ever could. Refused
/// while that one lives.
pub(crate) fn window_process_follow_focus_impl<'a>(
    env: Env<'a>,
    process: Term<'a>,
) -> NifResult<Term<'a>> {
    let process = process.decode::<LocalPid>()?;
    {
        let mut follower = lock(&FOLLOWER);
        if follower
            .process
            .is_some_and(|before| before != process && before.is_alive(env))
        {
            return Ok((atoms::error(), atoms::already_followed()).encode(env));
        }
        follower.process = Some(process);
    }
    crate::quitting::tell_unheard(env, &process);
    let left_behind = with_windows(|windows| {
        let left = |window: &Arc<ProcessWindow>| {
            !window.process.is_some_and(|process| process.is_alive(env))
        };
        windows
            .extract_if(|_id, window| left(window))
            .collect::<Vec<_>>()
    });
    for (_id, window) in left_behind {
        let _ = window.close();
    }
    Ok(atoms::ok().encode(env))
}

/// `Hob.Windows`, if there has been one. It may have died.
pub(crate) fn follower() -> Option<LocalPid> {
    lock(&FOLLOWER).process
}

#[derive(Debug, PartialEq)]
enum Look {
    Tell(Option<u64>),
    /// Again in a moment, if this is still the last move by then: between two windows none has
    /// the focus.
    Again(u64),
    Nothing,
}

impl Follower {
    /// `focused` has the focus as it moves, or a moment after the move numbered `since`.
    fn look(&mut self, focused: Option<u64>, since: Option<u64>) -> Look {
        match since {
            Some(moved) if moved != self.moves => return Look::Nothing,
            Some(_last_move) => {}
            None => self.moves += 1,
        }
        if self.focused == focused && !self.closed {
            Look::Nothing
        } else if focused.is_none() && since.is_none() {
            Look::Again(self.moves)
        } else {
            self.focused = focused;
            self.closed = false;
            Look::Tell(focused)
        }
    }
}

/// Window `id`, whose runtime is `runtime`, has left the screen, and with it the focus it may
/// have had. If nobody asked for that its process is told to look.
pub(crate) fn window_taken_away(runtime: &RuntimeState, id: u64) {
    if let Ok((waiting, process)) = runtime.events.close() {
        count_dropped(waiting);
        if let Some(process) = process {
            Notice {
                process,
                told: Told::Events,
                window_id: id,
            }
            .send();
        }
    }
    let mut follower = lock(&FOLLOWER);
    follower.closed |= follower.focused == Some(id);
}

/// Tells the follower which window has the focus, unless it knows (`Follower::look`). Returns the
/// move after which to look again in a moment. From the thread that draws.
pub(crate) fn tell_focus(focused: Option<u64>, since: Option<u64>) -> Option<u64> {
    let mut follower = lock(&FOLLOWER);
    match follower.look(focused, since) {
        Look::Tell(focused) => {
            if let Some(process) = follower.process {
                let _ = OwnedEnv::new()
                    .send_and_clear(&process, |env| (atoms::hob_focus(), focused).encode(env));
            }
            None
        }
        Look::Again(moved) => Some(moved),
        Look::Nothing => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn follower(focused: Option<u64>) -> Follower {
        Follower {
            process: None,
            focused,
            closed: false,
            moves: 0,
        }
    }

    #[test]
    fn a_focus_that_goes_from_window_to_window_is_never_told_as_lost() {
        let mut follower = follower(Some(1));
        assert_eq!(follower.look(None, None), Look::Again(1));
        assert_eq!(follower.look(Some(2), None), Look::Tell(Some(2)));
        // It leaves the second one too. The look after the first move comes now, and too early.
        assert_eq!(follower.look(None, None), Look::Again(3));
        assert_eq!(follower.look(None, Some(1)), Look::Nothing);
        assert_eq!(follower.look(Some(1), None), Look::Tell(Some(1)));
        assert_eq!(follower.look(Some(1), Some(3)), Look::Nothing);
    }

    #[test]
    fn a_focus_that_is_gone_is_told_once() {
        let mut follower = follower(Some(1));
        assert_eq!(follower.look(None, None), Look::Again(1));
        assert_eq!(follower.look(None, None), Look::Again(2));
        assert_eq!(follower.look(None, Some(1)), Look::Nothing);
        assert_eq!(follower.look(None, Some(2)), Look::Tell(None));
        assert_eq!(follower.look(None, None), Look::Nothing);
    }

    #[test]
    fn a_window_that_takes_the_id_of_a_closed_one_is_told() {
        let mut follower = follower(Some(1));
        follower.closed = true;
        assert_eq!(follower.look(Some(1), None), Look::Tell(Some(1)));
        assert_eq!(follower.look(Some(1), None), Look::Nothing);
    }
}

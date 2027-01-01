use crate::event_queue::{Pushed, Unheard};
#[cfg(feature = "real-gpui")]
use crate::file_dialogs::{encode_paths_event, Answer};
#[cfg(feature = "real-gpui")]
use crate::window_place::{encode_window_place_event, Place};
use crate::{atoms, SharedRuntime};
#[cfg(feature = "components")]
use crate::{TextPosition, TextSelection, TextTransaction};
#[cfg(feature = "components")]
use rustler::NifMap;
use rustler::{Atom, Encoder, Env, NifResult, Term};

include!("generated/event_geometry.rs");

#[cfg(feature = "components")]
use crate::element::component::display::FileDialogResult;

include!("generated/events.rs");

/// A path as the system has it, in Elixir a binary. Not a string: a file's name needn't be UTF-8.
#[derive(Clone, Debug, PartialEq, Eq)]
#[cfg_attr(not(feature = "components"), allow(dead_code))]
pub(crate) struct ExternalPath(pub(crate) Vec<u8>);

impl Encoder for ExternalPath {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        let mut binary = rustler::NewBinary::new(env, self.0.len());
        binary.as_mut_slice().copy_from_slice(&self.0);
        binary.into()
    }
}

impl<'a> rustler::Decoder<'a> for ExternalPath {
    fn decode(term: Term<'a>) -> NifResult<Self> {
        rustler::Binary::from_term(term).map(|binary| Self(binary.as_slice().to_vec()))
    }
}

/// Why nothing of a paste or a drop is given.
#[derive(Clone, Copy, Debug, PartialEq, Eq, rustler::NifUnitEnum)]
#[cfg_attr(not(feature = "components"), allow(dead_code))]
pub(crate) enum TransferRefusal {
    TooLarge,
}

#[cfg(feature = "components")]
impl TransferPayload {
    /// What was pasted or dropped, or that it was too large.
    pub(crate) fn of(
        given: Result<(Option<String>, Vec<Vec<u8>>), hob_core::transfer::TooLarge>,
    ) -> Self {
        let (refused, (text, paths)) = match given {
            Ok(given) => (None, given),
            Err(hob_core::transfer::TooLarge) => {
                (Some(TransferRefusal::TooLarge), Default::default())
            }
        };
        Self {
            text,
            external_paths: paths.into_iter().map(ExternalPath).collect(),
            refused,
        }
    }
}

include!("generated/event_payloads.rs");

include!("generated/event_contract.rs");
/// Pointer modifiers reported with a click, in canonical order. `primary` is
/// Command on macOS and Control elsewhere; `ctrl` is reported only where it is
/// not the primary modifier.
#[cfg(feature = "real-gpui")]
pub(crate) fn click_modifiers(
    modifiers: &crate::gpui::Modifiers,
    cx: &crate::gpui::App,
) -> Vec<String> {
    let primary = modifiers.secondary(cx);
    let ctrl = modifiers.control && cfg!(target_os = "macos");
    [
        (primary, "primary"),
        (ctrl, "ctrl"),
        (modifiers.alt, "alt"),
        (modifiers.shift, "shift"),
    ]
    .into_iter()
    .filter(|(held, _name)| *held)
    .map(|(_held, name)| name.to_string())
    .collect()
}

pub(crate) fn encode_click_event<'a>(
    env: Env<'a>,
    window_id: u64,
    event: String,
    modifiers: Vec<String>,
) -> NifResult<Term<'a>> {
    if modifiers.is_empty() {
        return encode_named_event(env, atoms::click(), window_id, event);
    }

    let modifiers = modifiers
        .iter()
        .map(|name| Atom::from_str(env, name).map(|atom| atom.to_term(env)))
        .collect::<NifResult<Vec<_>>>()?;
    let value = encode_event_map(
        env,
        vec![(Atom::from_str(env, "modifiers")?, modifiers.encode(env))],
    )?;
    encode_value_event(env, atoms::click(), window_id, event, value)
}

/// A window command; one the key's auto-repeat sent (the shortcut's key held down) carries
/// `value: %{repeat: true}`.
pub(crate) fn encode_command_event<'a>(
    env: Env<'a>,
    window_id: u64,
    event: String,
    repeat: bool,
) -> NifResult<Term<'a>> {
    if !repeat {
        return encode_named_event(env, atoms::command(), window_id, event);
    }

    let value = encode_event_map(
        env,
        vec![(Atom::from_str(env, "repeat")?, true.encode(env))],
    )?;
    encode_value_event(env, atoms::command(), window_id, event, value)
}

#[cfg(feature = "real-gpui")]
pub(crate) fn encode_window_appearance_event<'a>(
    env: Env<'a>,
    window_id: u64,
    dark: bool,
) -> NifResult<Term<'a>> {
    let mode = Atom::from_str(env, if dark { "dark" } else { "light" })?;
    encode_event_map(
        env,
        vec![
            (
                atoms::type_atom(),
                Atom::from_str(env, "window_appearance")?.to_term(env),
            ),
            (atoms::window_id(), window_id.encode(env)),
            (atoms::value(), mode.to_term(env)),
        ],
    )
}

/// `%{type: :ui_scale, window_id:, value: scale}`: a window with a process is drawn at another
/// UI scale.
#[cfg(feature = "real-gpui")]
pub(crate) fn encode_ui_scale_event<'a>(
    env: Env<'a>,
    window_id: u64,
    scale: f64,
) -> NifResult<Term<'a>> {
    encode_event_map(
        env,
        vec![
            (
                atoms::type_atom(),
                Atom::from_str(env, "ui_scale")?.to_term(env),
            ),
            (atoms::window_id(), window_id.encode(env)),
            (atoms::value(), scale.encode(env)),
        ],
    )
}

/// `%{type: :window_state, window_id:, value: %{minimized:, maximized:, fullscreen:,
/// display:, scale:}}`: the window's state after the window system changed it.
#[cfg(feature = "real-gpui")]
pub(crate) fn encode_window_state_event<'a>(
    env: Env<'a>,
    window_id: u64,
    minimized: Option<bool>,
    maximized: bool,
    fullscreen: bool,
    display: Option<u64>,
    scale: f64,
) -> NifResult<Term<'a>> {
    let value = encode_event_map(
        env,
        vec![
            (Atom::from_str(env, "minimized")?, minimized.encode(env)),
            (Atom::from_str(env, "maximized")?, maximized.encode(env)),
            (Atom::from_str(env, "fullscreen")?, fullscreen.encode(env)),
            (Atom::from_str(env, "display")?, display.encode(env)),
            (Atom::from_str(env, "scale")?, scale.encode(env)),
        ],
    )?;
    encode_event_map(
        env,
        vec![
            (
                atoms::type_atom(),
                Atom::from_str(env, "window_state")?.to_term(env),
            ),
            (atoms::window_id(), window_id.encode(env)),
            (atoms::value(), value),
        ],
    )
}

#[cfg(feature = "real-gpui")]
pub(crate) fn push_event(runtime: &SharedRuntime, event: NativeEvent) -> NifResult<()> {
    push_event_sequenced(runtime, event).map(|_sequence| ())
}

/// Queues `event` for the view and returns its sequence number: a rendered tree
/// carrying a sequence at least this was drawn after the view handled the event.
///
/// Only for the thread that draws: the process of a window that has one is told from here
/// (`crate::window_process::Notice`).
#[cfg(feature = "real-gpui")]
pub(crate) fn push_event_sequenced(runtime: &SharedRuntime, event: NativeEvent) -> NifResult<u64> {
    if let (NativeEvent::WindowCloseRequest { .. }, Some(window_id)) = (&event, runtime.own_window)
    {
        crate::unanswered::tell_close_clicked(window_id);
    }
    let pushed = queue_event(runtime, event)?;
    if let Some(notice) = crate::window_process::Notice::of(runtime, &pushed) {
        notice.send();
    }
    Ok(pushed.sequence)
}

/// Queues the answer to something the process `asker` asked for, and tells it. It comes to nothing if
/// that has the window no more. Only for the thread that draws.
#[cfg(feature = "real-gpui")]
pub(crate) fn push_answer(runtime: &SharedRuntime, event: NativeEvent, asker: rustler::LocalPid) {
    if let Ok(pushed) = runtime.events.push_answer(event, asker) {
        if let Some(notice) = crate::window_process::Notice::of(runtime, &pushed) {
            notice.send();
        }
    }
}

/// Queues `event` and tells nobody.
pub(crate) fn queue_event(runtime: &SharedRuntime, event: NativeEvent) -> NifResult<Pushed> {
    runtime.events.push(event).map_err(|Unheard| {
        #[cfg(feature = "real-gpui")]
        crate::window_process::count_dropped(1);
        rustler::Error::Term(Box::new("event_dropped"))
    })
}

/// The content of a window is larger than the window (`crate::overflow`): `{points, before, index}`
/// each way.
#[cfg(feature = "real-gpui")]
pub(crate) fn encode_content_overflow_event(
    env: Env,
    window_id: u64,
    across: Option<(f64, f64, u64)>,
    down: Option<(f64, f64, u64)>,
) -> NifResult<Term> {
    let value = encode_event_map(
        env,
        vec![
            (Atom::from_str(env, "across")?, across.encode(env)),
            (Atom::from_str(env, "down")?, down.encode(env)),
        ],
    )?;
    encode_event_map(
        env,
        vec![
            (
                atoms::type_atom(),
                Atom::from_str(env, "content_overflow")?.to_term(env),
            ),
            (atoms::window_id(), window_id.encode(env)),
            (atoms::value(), value),
        ],
    )
}

/// `id` was to get the focus and isn't there to take it (`WindowCommand::FocusElement`).
#[cfg(feature = "real-gpui")]
pub(crate) fn encode_focus_missed_event(env: Env, window_id: u64, id: String) -> NifResult<Term> {
    encode_event_map(
        env,
        vec![
            (
                atoms::type_atom(),
                Atom::from_str(env, "focus_missed")?.to_term(env),
            ),
            (atoms::window_id(), window_id.encode(env)),
            (atoms::id(), id.encode(env)),
        ],
    )
}

#[cfg(feature = "real-gpui")]
fn about_window(event: &NativeEvent) -> Option<u64> {
    match event {
        NativeEvent::WindowPlace { window_id, .. }
        | NativeEvent::WindowState { window_id, .. }
        | NativeEvent::WindowAppearance { window_id, .. } => Some(*window_id),
        _other => None,
    }
}

/// The queued event that `event` makes out of date, if it is one of those of which only the
/// latest counts: a drag, a pointer or a window that moved on. No other event may ever take the place of
/// another.
pub(crate) fn superseded(queued: &[NativeEvent], event: &NativeEvent) -> Option<usize> {
    #[cfg(feature = "components")]
    if let NativeEvent::Transfer {
        kind: InputKind::DragMove,
        window_id,
        value,
        ..
    } = event
    {
        return queued.iter().rposition(|pending| {
            matches!(
                pending,
                NativeEvent::Transfer {
                    kind: InputKind::DragMove,
                    window_id: pending_window_id,
                    value: pending_value,
                    ..
                } if pending_window_id == window_id
                    && pending_value.session_id == value.session_id
                    && pending_value.target_id == value.target_id
            )
        });
    }

    // Of a window that is being moved, resized or turned dark only the latest is worth telling.
    #[cfg(feature = "real-gpui")]
    if matches!(
        event,
        NativeEvent::WindowPlace { .. }
            | NativeEvent::WindowState { .. }
            | NativeEvent::WindowAppearance { .. }
    ) {
        return queued.iter().rposition(|pending| {
            std::mem::discriminant(pending) == std::mem::discriminant(event)
                && about_window(pending) == about_window(event)
        });
    }

    // A pointer move replaces a queued move of the same pointer: the view only needs the latest.
    #[cfg(feature = "real-gpui")]
    if let Some(key) = crate::element::pointer::is_move(event) {
        return queued
            .len()
            .checked_sub(1)
            .filter(|last| crate::element::pointer::is_move(&queued[*last]) == Some(key));
    }

    #[cfg(feature = "real-gpui")]
    if matches!(event, NativeEvent::UiScale { .. }) {
        return queued
            .iter()
            .position(|pending| matches!(pending, NativeEvent::UiScale { .. }));
    }

    #[cfg(not(feature = "real-gpui"))]
    let _ = (queued, event);
    None
}

#[cfg(feature = "components")]
fn encode_file_dialog_result(
    env: Env,
    operation_id: u64,
    result: FileDialogResult,
) -> NifResult<Term> {
    match result {
        FileDialogResult::Selected { name, data } => {
            let size = data.len() as u64;
            let mut binary = rustler::OwnedBinary::new(data.len())
                .ok_or_else(|| rustler::Error::Term(Box::new("file_allocation_failed")))?;
            binary.as_mut_slice().copy_from_slice(&data);

            encode_file_dialog_selected(
                env,
                operation_id,
                ExternalPath(name),
                size,
                binary.release(env).encode(env),
            )
        }
        FileDialogResult::Cancelled => encode_file_dialog_cancelled(env, operation_id),
        FileDialogResult::Error(reason) => encode_file_dialog_error(env, operation_id, reason),
    }
}

fn encode_event_map<'a>(env: Env<'a>, entries: Vec<(Atom, Term<'a>)>) -> NifResult<Term<'a>> {
    let keys = entries
        .iter()
        .map(|(key, _value)| key.to_term(env))
        .collect::<Vec<_>>();
    let values = entries
        .into_iter()
        .map(|(_key, value)| value)
        .collect::<Vec<_>>();

    Term::map_from_term_arrays(env, &keys, &values)
}

#[cfg(all(test, feature = "components"))]
mod tests {
    use super::*;

    fn movement(session_id: u64, target_id: &str, x: f64) -> NativeEvent {
        NativeEvent::Transfer {
            kind: InputKind::DragMove,
            window_id: 7,
            event: "move".to_string(),
            value: TransferEventValue {
                session_id,
                target_id: target_id.to_string(),
                x,
                y: 2.0,
                coordinate_space: crate::ui_scale::APP_COORDINATE_SPACE.to_string(),
                payload: None,
            },
        }
    }

    #[test]
    fn coalesces_latest_drag_movement_per_session_and_target() {
        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        push_event(&runtime, movement(10, "left", 1.0)).unwrap();
        push_event(&runtime, movement(10, "left", 3.0)).unwrap();
        push_event(&runtime, movement(11, "left", 4.0)).unwrap();
        push_event(&runtime, movement(10, "right", 5.0)).unwrap();

        let events = runtime.events.waiting();
        assert_eq!(events.len(), 3);
        assert!(matches!(
            &events[0],
            NativeEvent::Transfer { value, .. } if value.session_id == 10
                && value.target_id == "left" && value.x == 3.0
        ));
    }

    #[test]
    fn terminal_transfer_facts_are_not_coalesced() {
        let runtime = std::sync::Arc::new(crate::runtime::RuntimeState::new());
        push_event(&runtime, movement(10, "target", 1.0)).unwrap();
        push_event(
            &runtime,
            NativeEvent::Transfer {
                kind: InputKind::DragLeave,
                window_id: 7,
                event: "leave".to_string(),
                value: TransferEventValue {
                    session_id: 10,
                    target_id: "target".to_string(),
                    x: 2.0,
                    y: 2.0,
                    coordinate_space: crate::ui_scale::APP_COORDINATE_SPACE.to_string(),
                    payload: None,
                },
            },
        )
        .unwrap();

        assert_eq!(runtime.events.waiting().len(), 2);
    }
}

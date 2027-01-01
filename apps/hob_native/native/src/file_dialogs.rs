//! The system's dialogs for files. They can be open for minutes, and more than one at once: nothing
//! waits for them, and the answer is an event.

use crate::gpui::{PathDialog, PathDialogKind};
use crate::{atoms, gpui, push_event, NativeEvent, SharedRuntime, SharedWindow};
use futures::future::BoxFuture;
use rustler::{Atom, Binary, Encoder, Env, NifMap, NifResult, OwnedBinary, Term};
use std::path::{Path, PathBuf};

/// Shows the dialog. `None` is a dialog that was cancelled.
pub(crate) fn show(
    dialog: PathDialog,
    cx: &mut gpui::App,
) -> BoxFuture<'static, Result<Option<Vec<PathBuf>>, String>> {
    let receiver = cx.path_dialog(dialog);
    Box::pin(async move {
        match receiver.await {
            Ok(Ok(paths)) => Ok(paths),
            Ok(Err(error)) => Err(error.to_string()),
            Err(error) => Err(error.to_string()),
        }
    })
}

/// What a window with a process asks for (`Hob.Native`).
#[derive(NifMap)]
pub(crate) struct Request<'a> {
    kind: Atom,
    tag: String,
    multiple: bool,
    button: Option<String>,
    start: Option<Binary<'a>>,
    name: Option<String>,
    types: Vec<(String, Vec<String>)>,
}

/// The request, off the BEAM's terms.
pub(crate) struct Asked {
    tag: String,
    dialog: PathDialog,
}

impl Request<'_> {
    pub(crate) fn asked(self) -> Asked {
        let kind = if self.kind == atoms::open_files() {
            PathDialogKind::Files
        } else if self.kind == atoms::open_folders() {
            PathDialogKind::Folders
        } else {
            PathDialogKind::Save
        };
        Asked {
            tag: self.tag,
            dialog: PathDialog {
                parent: None,
                kind,
                multiple: self.multiple,
                button: self.button.map(Into::into),
                start: self.start.map(|start| path_of(start.as_slice())),
                name: self.name,
                types: self.types,
            },
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) enum Answer {
    Paths(Vec<Vec<u8>>),
    /// Nothing to tell, for `crate::external`.
    Done,
    Cancelled,
    Failed(String),
}

/// Shows the dialog for window `window_id`, which it belongs to, and tells its process the answer. `owner` is the process that
/// asked: another one that has the window by then doesn't know the tag.
pub(crate) fn ask_for_window(
    asked: Asked,
    parent: gpui::AnyWindowHandle,
    window_id: u64,
    owner: u64,
    state: SharedWindow,
    runtime: SharedRuntime,
    cx: &mut gpui::App,
) {
    let chosen = show(
        PathDialog {
            parent: Some(parent),
            ..asked.dialog
        },
        cx,
    );
    let event = asked.tag;
    cx.foreground_executor()
        .spawn(async move {
            let answer = match chosen.await {
                Ok(Some(paths)) => paths
                    .iter()
                    .map(|path| bytes_of(path))
                    .collect::<Result<Vec<_>, _>>()
                    .map_or_else(Answer::Failed, Answer::Paths),
                Ok(None) => Answer::Cancelled,
                Err(error) => Answer::Failed(error),
            };
            if state.owner() == owner {
                // Refused if the window has closed meanwhile.
                let _ = push_event(
                    &runtime,
                    NativeEvent::Paths {
                        window_id,
                        event,
                        answer,
                    },
                );
            }
        })
        .detach();
}

#[cfg(unix)]
fn bytes_of(path: &Path) -> Result<Vec<u8>, String> {
    use std::os::unix::ffi::OsStrExt;
    Ok(path.as_os_str().as_bytes().to_vec())
}

#[cfg(unix)]
pub(crate) fn path_of(bytes: &[u8]) -> PathBuf {
    use std::os::unix::ffi::OsStrExt;
    std::ffi::OsStr::from_bytes(bytes).into()
}

/// Windows can have names that are no text. Written as text such a name would be another file's.
#[cfg(not(unix))]
fn bytes_of(path: &Path) -> Result<Vec<u8>, String> {
    path.to_str()
        .map(|path| path.as_bytes().to_vec())
        .ok_or_else(|| "the name of the file is not valid text".to_string())
}

#[cfg(not(unix))]
pub(crate) fn path_of(bytes: &[u8]) -> PathBuf {
    String::from_utf8_lossy(bytes).into_owned().into()
}

pub(crate) fn encode_paths_event<'a>(
    env: Env<'a>,
    window_id: u64,
    event: String,
    answer: Answer,
) -> NifResult<Term<'a>> {
    let answer = match answer {
        Answer::Paths(paths) => {
            let paths = paths
                .iter()
                .map(|path| {
                    let mut binary = OwnedBinary::new(path.len())
                        .ok_or(rustler::Error::Term(Box::new("allocation_failed")))?;
                    binary.as_mut_slice().copy_from_slice(path);
                    Ok(binary.release(env).encode(env))
                })
                .collect::<NifResult<Vec<Term>>>()?;
            (atoms::ok(), paths).encode(env)
        }
        Answer::Done => atoms::ok().encode(env),
        Answer::Cancelled => atoms::cancelled().encode(env),
        Answer::Failed(reason) => (atoms::error(), reason).encode(env),
    };
    Term::map_from_pairs(
        env,
        &[
            (atoms::type_atom().encode(env), atoms::paths().encode(env)),
            (atoms::window_id().encode(env), window_id.encode(env)),
            (atoms::event().encode(env), event.encode(env)),
            (atoms::value().encode(env), answer),
        ],
    )
}

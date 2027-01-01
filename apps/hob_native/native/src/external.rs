//! Links and files the system opens, or shows in its file manager (`Hob.Socket.open_url/3`).
//! `Hob.Window.External` has checked them. The answer is an event, as that of a dialog for files is.

use crate::event::push_answer;
use crate::file_dialogs::{path_of, Answer};
use crate::gpui::ExternalTarget;
use crate::{atoms, gpui, NativeEvent, SharedRuntime};
use rustler::{Atom, Binary, LocalPid, NifMap, NifResult};

/// What a window with a process asks for (`Hob.Native`).
#[derive(NifMap)]
pub(crate) struct Request<'a> {
    kind: Atom,
    tag: String,
    target: Binary<'a>,
}

/// The request, off the BEAM's terms.
pub(crate) struct Asked {
    tag: String,
    target: ExternalTarget,
}

impl Request<'_> {
    pub(crate) fn asked(self) -> NifResult<Asked> {
        let target = self.target.as_slice();
        let target = if self.kind == atoms::open_url() {
            let url = std::str::from_utf8(target).map_err(|_| rustler::Error::BadArg)?;
            ExternalTarget::Url(url.to_string())
        } else if self.kind == atoms::open_file() {
            ExternalTarget::File(path_of(target))
        } else if self.kind == atoms::show_file() {
            ExternalTarget::Show(path_of(target))
        } else {
            return Err(rustler::Error::BadArg);
        };
        Ok(Asked {
            tag: self.tag,
            target,
        })
    }
}

/// Opens it for window `window_id` and tells `asker` how that went.
pub(crate) fn open(
    asked: Asked,
    parent: gpui::AnyWindowHandle,
    window_id: u64,
    asker: LocalPid,
    runtime: SharedRuntime,
    cx: &mut gpui::App,
) {
    let opened = cx.open_external(asked.target, Some(parent));
    let event = asked.tag;
    cx.foreground_executor()
        .spawn(async move {
            let answer = match opened.await {
                Ok(Ok(())) => Answer::Done,
                Ok(Err(error)) => Answer::Failed(format!("{error:#}")),
                Err(error) => Answer::Failed(error.to_string()),
            };
            let answer = NativeEvent::Paths {
                window_id,
                event,
                answer,
            };
            push_answer(&runtime, answer, asker);
        })
        .detach();
}

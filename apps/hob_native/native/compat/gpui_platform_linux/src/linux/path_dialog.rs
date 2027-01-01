// HOB PATCH: this file is ours.
//! The dialogs for files of the desktop portal (`Platform::path_dialog`).

use anyhow::{Result, anyhow, bail};
use ashpd::{
    WindowIdentifier,
    desktop::{
        ResponseError,
        file_chooser::{FileFilter, OpenFileRequest, SaveFileRequest, SelectedFiles},
    },
    zbus,
};
use futures::{
    StreamExt as _,
    future::{Either, select},
};
use gpui::{PathDialog, PathDialogKind};
use std::{os::unix::ffi::OsStrExt as _, path::PathBuf, pin::pin};

const PORTAL: &str = "org.freedesktop.portal.Desktop";

/// Shows `dialog` over the window `parent`. `None` is a dialog that was cancelled.
pub(super) async fn show(
    dialog: PathDialog,
    parent: Option<WindowIdentifier>,
) -> Result<Option<Vec<PathBuf>>> {
    match unless_portal_dies(ask(dialog, parent)).await {
        Some(answer) => paths(answer),
        None => bail!("the desktop's dialog has died"),
    }
}

/// What the portal answers to `ask`, or `None` if it dies first: then no answer would ever come.
pub(super) async fn unless_portal_dies<T>(ask: impl Future<Output = T>) -> Option<T> {
    // Before asking, so that a portal that dies at once isn't missed.
    let dies = pin!(portal_dies().await);
    let asked = pin!(ask);
    match select(asked, dies).await {
        Either::Left((answer, _)) => Some(answer),
        Either::Right((Ok(()), _)) => None,
        // It can't be watched, so only the answer is left to wait for.
        Either::Right((Err(_), asked)) => Some(asked.await),
    }
}

async fn ask(
    dialog: PathDialog,
    parent: Option<WindowIdentifier>,
) -> Result<SelectedFiles, ashpd::Error> {
    let filters = dialog.types.iter().map(filter);
    let request = match dialog.kind {
        PathDialogKind::Save => {
            SaveFileRequest::default()
                .identifier(parent)
                .modal(true)
                .title("Save File")
                .current_folder::<PathBuf>(dialog.start)?
                .current_name(dialog.name.as_deref())
                .filters(filters)
                .send()
                .await?
        }
        kind => {
            let folders = kind == PathDialogKind::Folders;
            OpenFileRequest::default()
                .identifier(parent)
                .modal(true)
                .title(if folders { "Open Folder" } else { "Open File" })
                .accept_label(dialog.button.as_ref().map(gpui::SharedString::as_str))
                .multiple(dialog.multiple)
                .directory(folders)
                .current_folder::<PathBuf>(dialog.start)?
                .filters(filters)
                .send()
                .await?
        }
    };
    request.response()
}

/// A pattern of the portal tells `PDF` from `pdf`, and people don't.
fn filter((label, endings): &(String, Vec<String>)) -> FileFilter {
    endings
        .iter()
        .fold(FileFilter::new(label), |filter, ending| {
            filter.glob(&pattern(ending))
        })
}

fn pattern(ending: &str) -> String {
    ending.chars().fold("*.".to_string(), |pattern, char| {
        if char.is_ascii_alphabetic() {
            let (lower, upper) = (char.to_ascii_lowercase(), char.to_ascii_uppercase());
            format!("{pattern}[{lower}{upper}]")
        } else {
            format!("{pattern}{char}")
        }
    })
}

fn paths(answer: Result<SelectedFiles, ashpd::Error>) -> Result<Option<Vec<PathBuf>>> {
    match answer {
        Ok(files) => local(files.uris().iter().map(|uri| uri.as_str())).map(Some),
        Err(ashpd::Error::Response(ResponseError::Cancelled)) => Ok(None),
        Err(ashpd::Error::Response(ResponseError::Other)) => {
            Err(anyhow!("the dialog ended without an answer"))
        }
        Err(ashpd::Error::PortalNotFound(_)) => {
            Err(anyhow!(super::platform::FILE_PICKER_PORTAL_MISSING))
        }
        Err(error) => Err(error.into()),
    }
}

/// All of them or an error: whoever chose three files must not get two without a word.
fn local<'a>(uris: impl ExactSizeIterator<Item = &'a str>) -> Result<Vec<PathBuf>> {
    let chosen = uris.len();
    let paths = uris
        .filter_map(|uri| url::Url::parse(uri).ok()?.to_file_path().ok())
        // No file has such a name.
        .filter(|path| !path.as_os_str().as_bytes().contains(&0))
        .collect::<Vec<_>>();
    if paths.is_empty() && chosen == 0 {
        bail!("the dialog gave no file");
    }
    if paths.len() < chosen {
        bail!(
            "{} of {chosen} chosen files have no path on this computer",
            chosen - paths.len()
        );
    }
    Ok(paths)
}

/// Ends when the portal that runs now, or is started for the dialog, is gone from the bus.
async fn portal_dies() -> impl Future<Output = Result<(), zbus::Error>> {
    let watched = async {
        let connection = zbus::Connection::session().await?;
        let bus = zbus::fdo::DBusProxy::new(&connection).await?;
        bus.receive_name_owner_changed_with_args(&[(0, PORTAL)])
            .await
    }
    .await;
    async move {
        let mut changes = watched?;
        while let Some(change) = changes.next().await {
            // It had an owner, and that one is gone. The next one doesn't know the dialog.
            if change.args()?.old_owner().is_some() {
                return Ok(());
            }
        }
        Err(zbus::Error::Failure("the bus is gone".into()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_files_or_an_error_that_counts() {
        let uris = |uris: &'static [&str]| local(uris.iter().copied());
        assert_eq!(
            uris(&["file:///a", "file:///caf%E9"]).unwrap(),
            [PathBuf::from("/a"), {
                use std::ffi::OsStr;
                PathBuf::from(OsStr::from_bytes(b"/caf\xe9"))
            }]
        );
        for (chosen, message) in [
            (
                &["file:///a", "smb://nas/b", "file:///c"][..],
                "1 of 3 chosen files have no path on this computer",
            ),
            (
                &["file:///a%00b"][..],
                "1 of 1 chosen files have no path on this computer",
            ),
            (&[][..], "the dialog gave no file"),
        ] {
            let error = local(chosen.iter().copied()).unwrap_err();
            assert_eq!(error.to_string(), message);
        }
    }

    #[test]
    fn a_pattern_takes_either_case() {
        assert_eq!(pattern("pdf"), "*.[pP][dD][fF]");
        assert_eq!(pattern("7z"), "*.7[zZ]");
    }
}

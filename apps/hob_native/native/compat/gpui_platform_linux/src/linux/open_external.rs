// HOB PATCH: this file is ours.
//! Hands links and files to the desktop (`Platform::open_external`).
//!
//! The portal first: it knows the window, so the desktop may bring the browser to the front, and it
//! says when nothing opens the file. Without one there is only xdg-open. No shell is asked by us, but
//! xdg-open is itself a shell script; it gets one argument, a checked link or a full path, so never an
//! option.

use super::path_dialog::unless_portal_dies;
use anyhow::{Result, bail};
use ashpd::{
    WindowIdentifier,
    desktop::{
        Request, ResponseError,
        open_uri::{OpenDirectoryRequest, OpenFileRequest},
    },
    zbus,
};
use gpui::{ExternalTarget, GraphicalEnvironment};
use std::{ffi::OsStr, fs::File, path::Path, process::Stdio};

pub(super) async fn open(
    target: ExternalTarget,
    parent: Option<WindowIdentifier>,
    environment: Option<GraphicalEnvironment>,
) -> Result<()> {
    match target {
        ExternalTarget::Url(url) => {
            let uri = ashpd::Uri::parse(&url)?;
            let asked = OpenFileRequest::default().identifier(parent).send_uri(&uri);
            match answer(asked).await {
                Some(answer) => answer,
                None => xdg_open(url.as_ref(), environment),
            }
        }
        ExternalTarget::File(path) => {
            let file = File::open(&path)?;
            let asked = OpenFileRequest::default()
                .identifier(parent)
                .send_file(&file);
            match answer(asked).await {
                Some(answer) => answer,
                None => xdg_open(path.as_os_str(), environment),
            }
        }
        ExternalTarget::Show(path) => show(&path, parent, environment).await,
    }
}

/// `None` if no portal took the request.
async fn answer(
    asked: impl Future<Output = Result<Request<()>, ashpd::Error>>,
) -> Option<Result<()>> {
    Some(match unless_portal_dies(asked).await {
        None => Err(anyhow::anyhow!("the desktop's portal has died")),
        Some(Err(error)) => {
            log::info!("no portal opens it: {error}");
            return None;
        }
        Some(Ok(request)) => match request.response() {
            // Somebody was asked which program to take, and took none.
            Ok(()) | Err(ashpd::Error::Response(ResponseError::Cancelled)) => Ok(()),
            Err(ashpd::Error::Response(ResponseError::Other)) => {
                Err(anyhow::anyhow!("the desktop has no program that opens it"))
            }
            Err(error) => Err(error.into()),
        },
    })
}

/// The portal shows a folder too, but not every desktop's selects the file in it.
async fn show(
    path: &Path,
    parent: Option<WindowIdentifier>,
    environment: Option<GraphicalEnvironment>,
) -> Result<()> {
    if let Err(error) = select_in_file_manager(path).await {
        log::info!("no file manager on the bus: {error}");
    } else {
        return Ok(());
    }
    let file = File::open(path)?;
    let asked = OpenDirectoryRequest::default()
        .identifier(parent)
        .send(&file);
    match answer(asked).await {
        Some(answer) => answer,
        None => xdg_open(path.parent().unwrap_or(path).as_os_str(), environment),
    }
}

async fn select_in_file_manager(path: &Path) -> Result<()> {
    let Ok(uri) = url::Url::from_file_path(path) else {
        bail!("the path has no address");
    };
    zbus::Connection::session()
        .await?
        .call_method(
            Some("org.freedesktop.FileManager1"),
            "/org/freedesktop/FileManager1",
            Some("org.freedesktop.FileManager1"),
            "ShowItems",
            &(vec![uri.as_str()], ""),
        )
        .await?;
    Ok(())
}

fn xdg_open(target: &OsStr, environment: Option<GraphicalEnvironment>) -> Result<()> {
    let mut command = std::process::Command::new("xdg-open");
    command
        .arg(target)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if let Some(environment) = environment {
        environment.apply_to(&mut command);
    }
    // The BEAM ignores SIGCHLD, so the kernel throws away how a child ended: that it has started is all
    // there is to know. `smol` collects the child where somebody has to.
    match smol::process::Command::from(command).spawn() {
        Ok(_child) => Ok(()),
        Err(error) => bail!("neither a desktop portal nor xdg-open is there: {error}"),
    }
}

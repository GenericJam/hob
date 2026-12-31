//! Quitting an app of windows with processes of their own (`Hob.Native`, "Quitting"). The native side
//! only tells `Hob.Windows` that the user or the system wants the app to quit, and for the system it
//! takes the answer.

use crate::{atoms, window_process};
use rustler::{Encoder, Env, LocalPid, NifResult, OwnedEnv, Term};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

#[derive(Clone, Copy, Debug, PartialEq)]
// Only macOS and Windows can hold the system back.
#[allow(dead_code)]
pub(crate) enum Quit {
    /// Quit in a menu, or its key.
    User,
    /// The session ends, and can be held back until then.
    System { until: Instant },
}

/// What nobody was there to hear: `Hob.Windows` is being restarted.
static UNHEARD: Mutex<Option<Quit>> = Mutex::new(None);

/// Tells `Hob.Windows`, or keeps it for the next one. From the thread that draws.
#[allow(dead_code)]
pub(crate) fn tell(quit: Quit) {
    let heard = window_process::follower().is_some_and(|process| {
        OwnedEnv::new()
            .send_and_clear(&process, |env| message(quit, env))
            .is_ok()
    });
    if !heard {
        *lock() = Some(quit);
    }
}

/// `process` is the new `Hob.Windows`. From its own call, whose environment is `env`.
pub(crate) fn tell_unheard(env: Env, process: &LocalPid) {
    let late = |quit: &Quit| matches!(quit, Quit::System { until } if *until <= Instant::now());
    if let Some(quit) = lock().take().filter(|quit| !late(quit)) {
        let _ = env.send(process, message(quit, env));
    }
}

fn lock() -> std::sync::MutexGuard<'static, Option<Quit>> {
    UNHEARD.lock().unwrap_or_else(PoisonError::into_inner)
}

fn message(quit: Quit, env: Env) -> Term {
    match quit {
        Quit::User => (atoms::hob_quit(), atoms::user()).encode(env),
        Quit::System { until } => {
            let left = until.saturating_duration_since(Instant::now());
            (atoms::hob_quit(), atoms::system(), milliseconds(left)).encode(env)
        }
    }
}

fn milliseconds(time: Duration) -> u64 {
    u64::try_from(time.as_millis()).unwrap_or(u64::MAX)
}

/// Whether the app lets the session end. On a dirty IO scheduler: `yes` can end the VM.
pub(crate) fn window_process_quit_answer_impl(env: Env, yes: bool) -> NifResult<Term> {
    system::answer(yes);
    Ok(atoms::ok().encode(env))
}

/// macOS doesn't wait for hob yet: GPUI has no `applicationShouldTerminate:`, so AppKit ends the
/// process at once. To hold it back, that method tells `Quit::System` and returns
/// `NSTerminateLater`, and `answer` calls `replyToApplicationShouldTerminate:` on the main thread.
/// With no answer in time it is replied YES.
#[cfg(target_os = "macos")]
mod system {
    pub(super) fn answer(_yes: bool) {}
}

/// Windows doesn't wait for hob yet: GPUI answers `WM_QUERYENDSESSION` with yes. To hold it back, a
/// window of hob's tells `Quit::System` with 3 seconds, gives `ShutdownBlockReasonCreate` a reason,
/// and answers the message as `answer` says, or with yes when the time is over.
#[cfg(target_os = "windows")]
mod system {
    pub(super) fn answer(_yes: bool) {}
}

/// Nothing waits on Linux. At the end of a session the VM gets SIGTERM and stops in order.
#[cfg(not(any(target_os = "macos", target_os = "windows")))]
mod system {
    pub(super) fn answer(_yes: bool) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_nobody_heard_is_kept_and_the_newest_counts() {
        let until = Instant::now() + Duration::from_secs(3);
        tell(Quit::User);
        assert_eq!(*lock(), Some(Quit::User));
        tell(Quit::System { until });
        assert_eq!(lock().take(), Some(Quit::System { until }));
    }
}

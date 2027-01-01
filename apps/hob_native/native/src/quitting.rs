//! Quitting an app of windows with processes of their own (`Hob.Native`, "Quitting"), and the click on
//! the Dock that brings its windows back. The native side only tells `Hob.Windows` that the user or the
//! system wants the app to quit, and for the system it takes the answer.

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

/// Tells `Hob.Windows`, or keeps it for the next one. Returns whether it was told. From the thread
/// that draws.
pub(crate) fn tell(quit: Quit) -> bool {
    loop {
        let process = window_process::follower();
        let heard = process.is_some_and(|process| {
            OwnedEnv::new()
                .send_and_clear(&process, |env| message(quit, env))
                .is_ok()
        });
        if heard {
            return true;
        }
        *lock() = Some(quit);
        if window_process::follower() == process {
            return false;
        }
        // The next one came meanwhile. It has taken this (`tell_unheard`), or looked too early.
        if lock().take().is_none() {
            return true;
        }
    }
}

/// `process` is the new `Hob.Windows`. From its own call, whose environment is `env`.
pub(crate) fn tell_unheard(env: Env, process: &LocalPid) {
    let late = |quit: &Quit| matches!(quit, Quit::System { until } if *until <= Instant::now());
    if let Some(quit) = lock().take().filter(|quit| !late(quit)) {
        let _ = env.send(process, message(quit, env));
    }
}

/// Tells `Hob.Windows` of a click on the Dock while none of the app's windows is to be seen. Nobody
/// waits for it: a `Hob.Windows` that is being restarted opens its first windows anyway.
pub(crate) fn reopen() {
    if let Some(process) = window_process::follower() {
        let _ = OwnedEnv::new().send_and_clear(&process, |_env| atoms::hob_reopen());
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

/// AppKit asks the application's delegate before it ends the process, and GPUI's delegate has no
/// `applicationShouldTerminate:`, which means yes. [`listen`](system::listen) gives it one.
#[cfg(target_os = "macos")]
pub(crate) mod system {
    use super::{tell, Quit};
    use crate::window_process;
    use objc::{
        class, msg_send,
        runtime::{class_addMethod, object_getClass, Imp, Object, Sel, NO, YES},
        sel, sel_impl,
    };
    use std::ffi::c_void;
    use std::sync::{Mutex, PoisonError};
    use std::time::{Duration, Instant};

    /// How long the session's end is held back. macOS gives up on logging out after 45 seconds
    /// and names the app that was in the way.
    const PATIENCE: Duration = Duration::from_secs(30);

    /// `kAEQuitReason`, in the Apple event with which the session ends. A Quit from the Dock or from
    /// a script has none.
    const WHY: u32 = u32::from_be_bytes(*b"why?");

    /// `NSApplicationTerminateReply`.
    #[derive(Clone, Copy, Debug, PartialEq)]
    #[repr(usize)]
    enum Reply {
        Cancel = 0,
        Now = 1,
        Later = 2,
    }

    /// AppKit's wait for a reply. There is one at a time, from its beginning until the reply has
    /// been sent, so no reply can go to another.
    struct Wait {
        /// Counts the waits, so that the end of one's time doesn't end the next.
        number: usize,
        state: State,
    }

    #[derive(Clone, Copy, Debug, PartialEq)]
    enum State {
        Nothing,
        Waiting,
        /// The reply, yes or no, is on its way to the main thread.
        Answered(bool),
    }

    static WAIT: Mutex<Wait> = Mutex::new(Wait {
        number: 0,
        state: State::Nothing,
    });

    impl Wait {
        /// The number of the new one, or `None` while there is one.
        fn begin(&mut self) -> Option<usize> {
            if self.state != State::Nothing {
                return None;
            }
            self.number += 1;
            self.state = State::Waiting;
            Some(self.number)
        }

        /// Whether `yes` is to be sent: each wait gets one reply. `number` is the one meant, if not any.
        fn answer(&mut self, number: Option<usize>, yes: bool) -> bool {
            let meant = number.is_none_or(|number| number == self.number);
            let waiting = meant && self.state == State::Waiting;
            if waiting {
                self.state = State::Answered(yes);
            }
            waiting
        }
    }

    fn wait() -> std::sync::MutexGuard<'static, Wait> {
        WAIT.lock().unwrap_or_else(PoisonError::into_inner)
    }

    extern "C" fn should_terminate(_delegate: &Object, _: Sel, _app: *mut Object) -> usize {
        let reply = if window_process::follower().is_some() {
            ask(session_ends())
        } else {
            // An app without `Hob.Windows`.
            Reply::Now
        };
        reply as usize
    }

    fn ask(session_ends: bool) -> Reply {
        // One that is asked to quit while it is being asked goes on with that.
        if wait().state != State::Nothing {
            return Reply::Cancel;
        }
        // After Quit the app ends by itself, so AppKit needn't wait. But if `Hob.Windows` is dead, and
        // maybe for good, only AppKit can end it: then it waits for the next one, and not for ever.
        if !session_ends && tell(Quit::User) {
            return Reply::Cancel;
        }
        let Some(number) = wait().begin() else {
            return Reply::Cancel;
        };
        on_main_thread_after(PATIENCE, number);
        tell(Quit::System {
            until: Instant::now() + PATIENCE,
        });
        Reply::Later
    }

    /// From the main thread, once GPUI has set its delegate.
    pub(crate) fn listen() {
        // SAFETY: the function has the signature that its type encoding gives: an unsigned long,
        // from the receiver, the selector and an object.
        unsafe {
            let app: *mut Object = msg_send![class!(NSApplication), sharedApplication];
            let delegate: *mut Object = msg_send![app, delegate];
            if delegate.is_null() {
                return;
            }
            let should_terminate: extern "C" fn(&Object, Sel, *mut Object) -> usize =
                should_terminate;
            class_addMethod(
                object_getClass(delegate).cast_mut(),
                sel!(applicationShouldTerminate:),
                std::mem::transmute::<extern "C" fn(&Object, Sel, *mut Object) -> usize, Imp>(
                    should_terminate,
                ),
                c"Q@:@".as_ptr(),
            );
        }
    }

    /// Whether AppKit is handling the event with which the session ends.
    fn session_ends() -> bool {
        // SAFETY: both messages return an object or nil, and nil takes any message.
        unsafe {
            let manager: *mut Object =
                msg_send![class!(NSAppleEventManager), sharedAppleEventManager];
            let event: *mut Object = msg_send![manager, currentAppleEvent];
            let why: *mut Object = msg_send![event, attributeDescriptorForKeyword: WHY];
            !why.is_null()
        }
    }

    pub(super) fn answer(yes: bool) {
        if wait().answer(None, yes) {
            on_main_thread(yes);
        }
    }

    /// Says yes if AppKit still waits: the VM has halted, which is the yes of an app with
    /// `on_quit: :stop`. Returns whether it did. The process ends then, and the loop doesn't return.
    pub(crate) fn halted() -> bool {
        let mut wait = wait();
        if wait.answer(None, true) {
            on_main_thread(true);
        }
        wait.state == State::Answered(true)
    }

    // libdispatch, in every process on macOS. AppKit waits in a loop of its own, which serves the
    // main queue too.
    extern "C" {
        static _dispatch_main_q: c_void;
        fn dispatch_async_f(queue: *const c_void, context: *mut c_void, work: Work);
        fn dispatch_after_f(when: u64, queue: *const c_void, context: *mut c_void, work: Work);
        fn dispatch_time(when: u64, delta: i64) -> u64;
    }

    type Work = extern "C" fn(*mut c_void);

    /// Never from within a call of AppKit's or GPUI's: the reply can end the process.
    fn on_main_thread(yes: bool) {
        extern "C" fn work(yes: *mut c_void) {
            send_reply(!yes.is_null());
        }
        // SAFETY: the context is a number, never read as a pointer.
        unsafe {
            dispatch_async_f(
                &raw const _dispatch_main_q,
                std::ptr::without_provenance_mut(usize::from(yes)),
                work,
            );
        }
    }

    fn on_main_thread_after(time: Duration, number: usize) {
        extern "C" fn work(number: *mut c_void) {
            if wait().answer(Some(number.addr()), true) {
                send_reply(true);
            }
        }
        let time = i64::try_from(time.as_nanos()).unwrap_or(i64::MAX);
        // SAFETY: as above. 0 is `DISPATCH_TIME_NOW`.
        unsafe {
            dispatch_after_f(
                dispatch_time(0, time),
                &raw const _dispatch_main_q,
                std::ptr::without_provenance_mut(number),
                work,
            );
        }
    }

    fn send_reply(yes: bool) {
        // Before the reply: AppKit may end the process in it, or ask again right after.
        wait().state = State::Nothing;
        // SAFETY: on the main thread, and only while AppKit waits for it (`Wait`).
        unsafe {
            let app: *mut Object = msg_send![class!(NSApplication), sharedApplication];
            let yes = if yes { YES } else { NO };
            let _: () = msg_send![app, replyToApplicationShouldTerminate: yes];
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn each_wait_gets_one_reply_and_the_next_begins_once_it_is_sent() {
            let mut wait = Wait {
                number: 0,
                state: State::Nothing,
            };
            assert!(!wait.answer(None, true));
            let first = wait.begin();
            assert!(first.is_some());
            assert_eq!(wait.begin(), None);
            assert!(wait.answer(None, false));
            // The reply isn't sent yet, and stays what it is.
            assert!(!wait.answer(first, true));
            assert_eq!(wait.state, State::Answered(false));
            assert_eq!(wait.begin(), None);
            wait.state = State::Nothing;
            let second = wait.begin();
            assert!(!wait.answer(first, true));
            assert!(wait.answer(second, true));
        }
    }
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

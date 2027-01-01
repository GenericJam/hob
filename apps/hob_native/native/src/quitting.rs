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

    struct Wait {
        /// Counts the waits, so that the end of one's time doesn't end the next.
        number: usize,
        /// AppKit waits for a reply.
        waiting: bool,
    }

    static WAIT: Mutex<Wait> = Mutex::new(Wait {
        number: 0,
        waiting: false,
    });

    impl Wait {
        fn begin(&mut self) -> usize {
            self.number += 1;
            self.waiting = true;
            self.number
        }

        /// Whether there was one to end: each gets one reply. `number` is the one meant, if not any.
        fn end(&mut self, number: Option<usize>) -> bool {
            let meant = number.is_none_or(|number| number == self.number);
            meant && std::mem::take(&mut self.waiting)
        }
    }

    fn wait() -> std::sync::MutexGuard<'static, Wait> {
        WAIT.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// `asked`: whether there is a `Hob.Windows` to ask. An app without one quits at once. After
    /// Quit the app ends by itself, so AppKit needn't wait for it.
    fn reply(asked: bool, session_ends: bool) -> Reply {
        match (asked, session_ends) {
            (false, _) => Reply::Now,
            (true, false) => Reply::Cancel,
            (true, true) => Reply::Later,
        }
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

    extern "C" fn should_terminate(_delegate: &Object, _: Sel, _app: *mut Object) -> usize {
        let reply = reply(window_process::follower().is_some(), session_ends());
        match reply {
            Reply::Now => {}
            Reply::Cancel => tell(Quit::User),
            Reply::Later => {
                let number = wait().begin();
                on_main_thread_after(PATIENCE, number);
                tell(Quit::System {
                    until: Instant::now() + PATIENCE,
                });
            }
        }
        reply as usize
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
        if wait().end(None) {
            on_main_thread(yes);
        }
    }

    /// Says yes if AppKit still waits: the VM has halted, which is the yes of an app with
    /// `on_quit: :stop`. Returns whether it did. The process ends then, and the loop doesn't return.
    pub(crate) fn halted() -> bool {
        let waited = wait().end(None);
        if waited {
            on_main_thread(true);
        }
        waited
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
            if wait().end(Some(number.addr())) {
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
        fn only_the_end_of_the_session_is_held_back_and_only_with_windows_to_ask() {
            assert_eq!(reply(false, true), Reply::Now);
            assert_eq!(reply(false, false), Reply::Now);
            assert_eq!(reply(true, false), Reply::Cancel);
            assert_eq!(reply(true, true), Reply::Later);
        }

        #[test]
        fn each_wait_gets_one_reply_and_an_old_ones_time_does_not_end_the_next() {
            let mut wait = Wait {
                number: 0,
                waiting: false,
            };
            assert!(!wait.end(None));
            let first = wait.begin();
            assert!(wait.end(None));
            assert!(!wait.end(Some(first)));
            let second = wait.begin();
            assert!(!wait.end(Some(first)));
            assert!(wait.end(Some(second)));
            assert!(!wait.end(None));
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

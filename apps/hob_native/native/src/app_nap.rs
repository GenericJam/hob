//! App Nap: macOS slows down an app none of whose windows can be seen. For a hob app that is
//! the whole Erlang VM, whose timers then run seconds late. [`prevent`] tells macOS that the
//! app is doing something the user asked for, which is its documented way out.

/// Whether `HOB_APP_NAP=1` lets macOS slow the app down. Read once, when GPUI starts.
pub(crate) fn allowed() -> bool {
    std::env::var_os("HOB_APP_NAP").is_some_and(|value| value == "1")
}

/// `NSActivityUserInitiatedAllowingIdleSystemSleep`: no App Nap, but the Mac still goes to
/// sleep by itself. `NSActivityUserInitiated` without `NSActivityIdleSystemSleepDisabled`.
const ACTIVITY: u64 = 0x00FF_FFFF & !(1 << 20);

/// Keeps macOS from slowing the process down, until it ends.
pub(crate) fn prevent() {
    use objc::{class, msg_send, runtime::Object, sel, sel_impl};

    // SAFETY: the reason is a NUL-terminated UTF-8 string that NSString copies. macOS ends
    // the activity when its token is released: this one is retained and never released.
    unsafe {
        let info: *mut Object = msg_send![class!(NSProcessInfo), processInfo];
        let reason: *mut Object = msg_send![
            class!(NSString),
            stringWithUTF8String: c"The Erlang VM keeps its time".as_ptr()
        ];
        let activity: *mut Object =
            msg_send![info, beginActivityWithOptions: ACTIVITY reason: reason];
        let _: *mut Object = msg_send![activity, retain];
    }
}

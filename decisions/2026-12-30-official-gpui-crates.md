# The official gpui crates, with patched copies of five

- Date: 2026-12-30
- Status: accepted
- Source: hob#6

## Context

hob built against a git revision of Zed and one of gpui-component, with patched copies of six
crates. Zed's main branch no longer contains gpui: it is published on crates.io from its own
repository, and gpui-component 1.2.0 is built on it. The lock file was the only thing naming
the Zed revision, so every change to a patch entry meant repairing the cargo cache by hand.

## Decision

- gpui 0.3.0 and its family, and gpui-component and gpui-base 1.2.0, from crates.io, each
  pinned exactly (`=`): two gpui versions in one build are two sets of types.
- The crates we change are copies in `apps/hob_native/native/compat`, first committed byte for
  byte as published (`4b992e9e`), so `git diff 4b992e9e -- <crate>` is our patch. Every change
  carries `HOB PATCH`.
- Rust 1.100.0, the version gpui pins. gpui-macros 0.3.0 doesn't compile with 1.95.
- **The accessible text field is gpui-base's.** Our own wrapper, with the text runs, selection
  and value actions written for #108, is gone: gpui-base now has them on the editor itself. Keeping
  ours would have meant patching its private text code to reach the same result. What we still
  add: a disabled field says so, and a masked one stays a password field that gives no text
  also while its eye button shows it. gpui-base would make it a plain text field then, read
  aloud by a screen reader.
- **What a view renders is never an edit.** The new crates hold less than any value (a single
  line drops line breaks and tabs), so hob gives a control its value in the form the control
  keeps before comparing the two. Otherwise the control reports a change nobody made.
- **An open dialog is gpui-component's own node,** with its title and its close button in it.
  hob's content inside it, which has the focus, is a plain group: a node without a role isn't
  in the tree. The macOS focus forwarder stays; gpui_platform_macos 0.3.0 has none.
- **A dialog closes at once.** gpui-component's fades out for 250 ms and takes the clicks on
  its place meanwhile: quick users, recorded flows and tests lost them. It still slides in.
- Switches and selects have the role, name, focus and Tab stop gpui-component gives them. Our
  wrappers gave them a second time.
- On Linux hob makes the platform with `linux_platform(WindowingModes::all())`.
  `current_platform` opens no windows when `GPUI_HEADLESS` is set to anything, "0" included.
  `HOB_HEADLESS` is ours and means something else: real windows that are never shown.
- Windows are opened with gpui's public, asynchronous `App::open_window`; commands after an
  open wait for it. Making the private synchronous one public would have been one more patch.

Turned down: `gpui-fast`, gpui-component's own fork of gpui, which is an optional feature that
stays off; and Zed's async-process fork, which only adds adopting a macOS child by its pid.

## Consequences

- Updating is copying a published crate in and applying our diff (`compat/README.md`).
- Two versions of some crates are built: `ashpd` (gpui_platform_linux 0.13, gpui-base 0.14)
  with `zbus`, `jiff`, and gpui's macros (gpui-component takes them from `gpui-pre-macros`).
  They are theirs, and nothing we name decides it.
- Precompiled libraries must be built with Rust 1.100 or later.

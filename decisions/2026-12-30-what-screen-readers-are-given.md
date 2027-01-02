# hob gives the dialog and the focus to screen readers itself

- Date: 2026-12-30
- Status: accepted; the dialog's role superseded by 2026-12-30-official-gpui-crates.md
- Source: #29, found in the first round of #9

## Context

On macOS an open dialog was not in the accessibility tree, nothing had the focus when it opened, and
its close button had no name. Also, a screen reader that asked macOS for the focused element was
always given the window, even while a text field had the focus.

- gpui-component draws a panel around a dialog and gives it the `Dialog` role, but no node for it
  reaches the tree. The focus is on hob's own content inside the panel, which had no role, and GPUI
  makes no node without one. Why the panel gets no node wasn't found.
- GPUI makes a view inside the window's content view the first responder. AccessKit answers for the
  content view. macOS asks the first responder, gets nothing, and falls back to the window.

## Decision

- **The dialog's content has the `Dialog` role and the title.** It is what has the focus. The tree
  then has one dialog and not two, which a native test holds on every system.
- **`forward_focus` adds AccessKit's focus forwarder to GPUI's window class,** once, when the first
  window opens. AccessKit offers it for toolkits that put the keyboard elsewhere than on the content
  view. hob names `accesskit_macos` for this, at the version GPUI uses.
- **`os_a11y` on macOS takes the focus from the window,** as a screen reader does. Asking each
  element said yes while macOS still gave the window.

Turned down:

- A role and a title on gpui-component's panel. It was tried and changed nothing.
- Making the content view the first responder, or attaching AccessKit to GPUI's inner view. Both
  need a patched copy of `gpui_macos`, which hob doesn't have today.

## Consequences

- If a later gpui-component exposes its panel, there will be two dialogs, one in the other. The native
  test fails then, and the role on the content can go.
- The forwarder is for `GPUIWindow`. hob opens no `GPUIPanel`; if it does, that class needs it too.
- If hob and GPUI ever use different versions of `accesskit_macos`, there are two copies of it in the
  library. The forwarder only passes the question on, so it would still work, but bring them together.
- The inspector still fills in roles and names itself (#33), so it can look right when this breaks.
  The native test and `os_a11y` are what to trust.

## Since then (2 January 2027)

With gpui-component 1.2 the dialog around the content has the role and the title, and the content, which has the
focus, became a group without a name. The tree had everything, and VoiceOver said nothing of the title: it says
what gets the focus. Read from its last phrase on macOS 27.2.1, before "New name edit text Rename button group",
and now "Rename the note group", then "You are currently on a group, inside of a dialogue". So the group has the
title as well.

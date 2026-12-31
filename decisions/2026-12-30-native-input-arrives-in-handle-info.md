# Native input arrives in handle_info/2

- Date: 2026-12-30
- Status: accepted; built. What the controls send and close requests come from native code
  (`Hob.Native.GPUI`), menu commands and file drops not yet. The names of the events:
  `2026-12-31-on-and-the-event-name-its-message.md`
- Source: GenericJam/gpui#150, "Decided" 6; GenericJam/mob#322

## Context

The fork follows LiveView: a click calls `handle_event/3`, and window events have a callback
of their own, `handle_window_event/3`.

mob began with the same plan and changed it in April 2026. Its record,
`2026-04-15-native-input-arrives-in-handle-info.md` (GenericJam/mob#322), was reconstructed
later: the history in it is from git, and the reason is Kevin's recollection. That reason is
that LiveView's `handle_event/3` serves one predictable stream, the browser's events over
one WebSocket, while an app on a device hears from many sources, and the OS adds more over
time. A new source then needs a new message shape, not a new callback.

## Decision

Do as mob does. Everything native tells a window's process arrives in `handle_info/2`, in
one message shape:

- `{:click, tag, info}`, so `on_click={:save}` arrives as `{:click, :save, info}`. `info` has the
  keys held (`2026-12-30-a-click-brings-the-keys-held.md`; this record first said `{:click, tag}`);
- `{:change, tag, value}`;
- menu commands, file drops, and window and system events.

A UI event that nothing handles **warns in development**. mob's default `handle_info/2`
ignores messages it doesn't know, so there a mistyped tag does nothing and says nothing.

Turned down: LiveView's `handle_event/3`, for mob's reason above.

## Consequences

- There is one place to look, and one path to protect, for everything a window hears.
- It differs from LiveView, so people and agents coming from there will expect
  `handle_event/3` and propose changing it back. This record is the answer.
- Native events share `handle_info/2` with ordinary messages, such as a task's result.
- mob has since added callbacks where that fitted better: `handle_async/3`, and
  `handle_back/1`, which its router calls because it needs an answer. The rule is about what
  native code tells a window, not a ban on other callbacks.

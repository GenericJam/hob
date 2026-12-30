# An edit is always answered with a tree

- Date: 2026-12-30
- Status: accepted. The fork's behaviour was read in its code, not run
- Source: `gpui_components/native/src/controlled.rs` and `guides/ui/forms-and-controls.md` in the
  fork

## Context

A window that renders the same tree as before doesn't send it. But a native text field shows what
the user typed until a tree has counted that edit. The app refuses an edit by rendering the old
value. That tree is unchanged, so it would not be sent, and the refused text would stay.

## Decision

After a `{:change, tag, value}` the tree is sent even if it is unchanged. After any other event an
unchanged tree is not sent.

The other side of it is part of the contract in `Hob.Native`: only controls that report with
`{:change, _, _}` may hold anything back until they are answered.

Turned down: sending every tree. A click that changes nothing would cost a whole tree.

## Consequences

- Typing sends one tree per batch of events even if the app ignores it.
- A new native control that waits for an answer has to report with `{:change, tag, value}`. In the
  fork a dialog's open state waits too, so closing one has to arrive that way.

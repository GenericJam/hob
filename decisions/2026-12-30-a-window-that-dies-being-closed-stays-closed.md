# A window whose process dies while it is asked to close stays closed

- Date: 2026-12-30
- Status: accepted
- Source: an open question of the first version of the window core

## Context

A window whose process dies is opened again (`2026-12-30-one-process-per-window.md`).
`handle_close/1` can be what kills it. The user pressed the close button, and the window comes back
without its state.

## Decision

It stays closed, whoever asked: the close button, `Hob.Windows.close/3` or another window. Its
state is gone either way, and closing it is what was asked. An error says so in the log.

For that the window's process tells the coordinator when its close button is being answered, and
when the answer was no. That is no ordinary event: it happens as often as someone closes a window.

A `handle_close/1` that only raises still keeps the window open, with its state.

## Consequences

- A bug that kills the process in `handle_close/1` loses unsaved work without a window to show for
  it. Restarting would lose the same work.
- While the button is being answered, opening the same name waits for the answer, as it does for the
  other ways to close.

# What a callback asks for waits for the render

- Date: 2026-12-30
- Status: accepted
- Source: an open question of the first version of the window core

## Context

A callback can start a task, cancel one, and open, focus or close windows. In mob, and in the
first version here, `start_async/3` acted at once. A callback that raises keeps the window's
state from before it, and so does a state `render/1` can't draw
(`2026-12-30-one-process-per-window.md`). By then the task was running, or the one it
replaced was gone, and the state that was kept knew nothing of it: `handle_async/3` was never
called.

## Decision

`Hob.Socket` only notes these requests. The window's process carries them out, in the order they
were made, once the callback has returned, its result has been rendered and the tree was given to
the native side, whether that took it or not. The requests of a callback that failed, or whose
result can't be rendered, are dropped with it.

A callback that closes its own window is the exception. Its result is not rendered, as nothing
would show it, and its requests are carried out, except that no task is started: tasks are stopped
before `terminate/2`, so that they can't race with what it saves.

If an event before it in the same batch left a state that can't be rendered, the closing callback
ran on that state. The window then closes in the last state that could be rendered, and nothing else
the callback changed or asked for counts. Running it again on the good state was turned down: that
would handle its event twice.

Turned down: acting at once and undoing it after a failure. A cancelled task can't be brought
back, and a window that opened has been seen.

## Consequences

- A failed callback leaves nothing behind: no task, no window, no state.
- A task starts after its callback returns. `start_async/3` followed by slow work in the same
  callback runs one after the other, not side by side.
- `close_window(socket) |> open_window(own_name, ...)` works, because the order is kept.

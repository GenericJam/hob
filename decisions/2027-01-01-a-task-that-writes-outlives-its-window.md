# A task that writes outlives its window

- Date: 2027-01-01
- Status: accepted; built
- Source: hob#142

## Context

A task of `Hob.Socket.start_async/3` ended with its window. Somebody who followed our own rules deleted a
note in one, closed the window, and the note was still there. Nothing had said that the write was cut off.

## Decision

- **`on_close: :finish` lets a task run to its end,** whether its window closes, crashes or is killed. It is
  said for each task, because for a search ending with the window is right.
- **Such tasks run under hob's own supervisor,** from their start: a task can't be moved later. So neither
  the end of the window nor a crash of `Hob.Windows` ends them. The next `Hob.Windows` finds them by a
  reference in its child specification, which a restart leaves as it is.
- **Those with one name of one window are a queue.** Side by side an older save could end last and write over
  a newer one. The queue belongs to the window's name, so a new process, or the window opened again, waits
  behind what the old one started. The window hears the outcome of each.
- **Quit waits for them once the windows have ended, and before `:on_quit`,** since a repo stops with the
  app. All of them together have the `:close_timeout`, or 5 seconds if that is `:infinity`. The log names
  what was cut off and how many never began. Stopping by a supervisor waits the same.
- **A callback that closes its window starts them too.** To delete something and close is one step.
- **What nobody hears any more goes into the log:** that the task finished, or its error, in production
  without the content.
- **An outcome is heard when the window says so,** not when it was sent. A window that runs its
  `terminate/2` is alive and reads nothing any more; an error of that moment would be told to nobody.
- **Without the option a task ends with its window, as before.** In development the log says so once for each
  name. `Hob.Test.ended_tasks/1` gives the names and fails nothing, as a search that is cut off is right.

Turned down:

- **`:finish` for every task.** An app would wait for each download when it quits.
- **Replacing a task of the same name, as without the option.** Of two quick deletes the first was lost.
- **Running them side by side.** See above.

## Consequences

- A save for each key that is pressed makes a long queue. The docs show how to wait for the answer first.
- If the supervisor above `Hob.Windows` is restarted itself, the new windows don't wait behind the tasks of
  the old ones, and Quit doesn't know those. They still run to their end.
- If the VM is killed, or the time is up that the system gives at the end of a session, the tasks end.
- `child_spec/1` gives `Hob.Windows` twice the `:close_timeout` and 5 seconds to stop: once for the windows
  and once for the tasks.

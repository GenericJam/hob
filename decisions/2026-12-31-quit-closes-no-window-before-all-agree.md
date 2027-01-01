# Quit closes no window before all have agreed

- Date: 2026-12-31
- Status: accepted; built in `Hob.Windows`, tried on Linux with two real windows
- Source: hob#67, row 8 of #62. Carries out
  `2026-12-30-close-asks-the-window-and-quit-asks-every-window.md`, which left the how open

## Decision

- **The native side only says that the user wants to quit,** `{:hob_quit, :user}`, to `Hob.Windows`. That
  knows already which window refused, crashed or is gone.
- **First all are asked, one after the other, then all are closed.** `handle_close/1` answers as for the
  close button, but after `{:close, socket}` the window stays, with the new socket. The first that
  stays ends the quit and gets the focus, for the question it probably shows. No window has gone by
  then.
- **A window that crashes as it is asked stays closed,** as with its close button
  (`2026-12-30-a-window-that-dies-being-closed-stays-closed.md`), so it counts as agreed. If
  `handle_close/1` only raises, the window stays, and the quit ends.
- **A window that doesn't answer within the `:close_timeout` ends the quit too.** Its close button
  would do nothing either. If it still hasn't answered when the user quits again, it isn't asked and
  is closed with the others: the user has insisted, and Quit must not be impossible for good.
- **Then `System.stop/1`,** which lets supervisors and `terminate/2` finish. In `iex` hob only logs it: a
  click on Quit must not end the shell. `:on_quit` sets it. In a test it never ends the VM. (Changed on
  2027-01-01. Until then `mix run` only logged it too, and a beginner sat before a terminal that hung:
  `2027-01-01-the-app-ends-with-its-last-window.md`.)
- **The end of the session asks too,** with `{:hob_quit, :system, within_ms}`. The native side sends the
  limit along, as each system has its own patience. Half of it is for the answers, and every window
  gets an equal part, so a stuck one doesn't take away the others' say. No answer counts as agreed:
  the system kills an app that keeps it waiting. The reply is `c:Hob.Native.quit_answer/1`.
- **`:yes` may end the VM at once,** as macOS does, so it comes last. With `on_quit: :stop` it doesn't
  come at all: the VM would be gone before the rest of the app, the settings for example, has saved.
  There the end of the VM is the yes.

Turned down:

- Closing each window as it agrees. After a refusal half of the app would be gone.
- Killing a window that is slow to answer the first time. It may be saving.

## Consequences

- `handle_close/1` can run and the window goes on. It should answer and save, not take anything apart;
  that belongs in `terminate/2`.
- What the user types in a window that has agreed, while another is asked, can be lost. Only a window
  that is slow to answer makes that time longer than a moment.
- **Windows isn't held back yet.** Its half has a place in `quitting.rs`; until then it ends the app at once.
  The Mac is: `2026-12-31-the-mac-asks-before-a-log-out.md`.
- On Linux the VM gets SIGTERM at the end of a session. Tried with two windows whose `terminate/2` takes
  200 ms: both ran, and the VM ended after 252 ms with status 0. No window is asked. That would need
  the session monitor of the desktop portal.

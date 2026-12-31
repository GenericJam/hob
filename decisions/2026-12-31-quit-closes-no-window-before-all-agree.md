# Quit closes no window before all have agreed

- Date: 2026-12-31
- Status: accepted; built in `Hob.Windows`, tried on Linux with two real windows
- Source: hob#67, row 8 of #62. Carries out
  `2026-12-30-close-asks-the-window-and-quit-asks-every-window.md`, which left the how open

## Decision

- **The native side only says that the user wants to quit,** `{:hob_quit}`, to `Hob.Windows`. That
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
- **Then `System.stop/0`,** which lets supervisors and `terminate/2` finish. While developing, with
  Mix running outside `:prod` or in `iex`, hob only logs it: a click on Quit must not end the shell.
  `:on_quit` sets it.

Turned down:

- Closing each window as it agrees. After a refusal half of the app would be gone.
- Killing a window that is slow to answer the first time. It may be saving.

## Consequences

- `handle_close/1` can run and the window goes on. It should answer and save, not take anything apart;
  that belongs in `terminate/2`.
- What the user types in a window that has agreed, while another is asked, can be lost. Only a window
  that is slow to answer makes that time longer than a moment.
- **When the system ends the session, nobody is asked yet.** On Linux the VM gets SIGTERM and stops in
  order, so `terminate/2` runs. On macOS and Windows GPUI agrees at once.

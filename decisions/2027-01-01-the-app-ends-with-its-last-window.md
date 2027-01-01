# The app ends with its last window, but on macOS it stays

- Date: 2027-01-01
- Status: accepted; built in `Hob.Windows`
- Source: hob#67, and hob_dev's question there

## Decision

- **No window left means the end,** on Windows and Linux. On macOS the app stays, and a click on the Dock
  opens the windows of `open:` again. That is what people know from each system.
- **It is counted, not guessed:** the app ends when the coordinator has no window any more, whoever or
  whatever closed the last one: the user, the app, a crash too many, an open that failed. So there is no
  list of cases to forget one of. It happens once each time, only after a window has been open, and not
  while the first ones are still being opened. A window that the last one opens from its `handle_close/1`
  comes first, since its request is sent before that one's process ends.
- **Every window counts,** a small one too. An option for windows that don't can come when an app needs it.
- **It goes the way of Quit,** so `:on_quit` and what the app saves at its end are the same. Nobody is asked:
  there is no window.
- **Tasks with `on_close: :finish` are waited for,** as with Quit, so what the last window saves as it closes is
  saved. Meanwhile no window opens. If the app stays (`:stay_running`), a `reopen/0` from that time is done
  after it.
- **After a window that was given up on, the exit status is 1.** A program that watches the app can tell a
  crash from a user who is done.
- **`:on_last_window_closed`** is `:system` (the above, by default), `:quit`, `:stay` or a function, for an app with an icon in the tray. The function gets
  nothing and decides by itself, with `quit/0` at hand. It could have returned `:quit` or `:stay`, but then
  it couldn't wait for an answer of its own.
- **`mix run` really stops,** with the last window and with Quit. It only logged it, and a beginner sat
  before a terminal that did nothing. In `iex` the app stays, as a click must not end the shell, and the
  log says `reopen()`. In tests nothing ends: a test that closes its window isn't about the app. Tests are the
  Mix environment `:test`, or ExUnit running: window tests may have an environment of their own, and a run that
  stops in the middle ends with status 0, as if it had passed.
- **`config :hob, :stay_running, true` wins over all of it,** the app's own `:on_quit` too. `mix hob.host` runs in
  the VM of an app on another machine; if that ended, somebody would have to walk there. It is a
  key of `:hob` so that hob_dev needs no function of hob to set it.
- **`reopen/0` finds the only `Hob.Windows` that runs,** for who doesn't know the app's module. With several it
  raises, and names them.

- **The window of `Hob.Storage` has `:system`, whatever the app's config says.** An app in the tray has `:stay`
  there. If its data can't be read and somebody closes the window that says so, it would run on without a window,
  an icon or its data.

## Consequences

- An app that opens its first window late, such as after a question at the command line, isn't ended
  before: nothing has been open.
- An app that calls `System.stop/0` in `handle_close/1` no longer needs to, and its tests no longer end the VM.
- On macOS an app whose window with a problem is closed stays, and a click on the Dock shows that window again.

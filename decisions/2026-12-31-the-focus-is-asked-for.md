# An element's focus is asked for on the socket

- Date: 2026-12-31
- Status: accepted; built for `Hob.Window`
- Source: hob#83. Of 14 models that had to put the caret in a field, 14 wrote `focus(socket, id)`

## Decision

- **`Hob.Socket.focus(socket, id)`** is a request like `open_window`: carried out once the callback
  has returned and what it changed is on the screen. So the element may be one that this very change
  brings, also in a dialog that opens with it.
- **Of several, the last one asked for has the focus.**
- **An `id` that isn't there is named in the log, in development.** So is one of an element that can't
  have the focus, such as a plain `div`. Four frames pass before hob says so: a dialog draws what is
  in it a little late.
- **The app isn't told.** It could do nothing with it but fix the code.
- The window isn't brought to the front. That is `focus_window/2`.

Turned down: `focus_request={n}`, a number to count up, in a `Hob.Window`. The app has to keep a
counter that says nothing about its state. It stays for `Hob.Runtime`.

## Consequences

- In a window that isn't drawn, because it is minimized, the element gets the focus when it is shown.
- If the same step takes the element away again, the log names it.

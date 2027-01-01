# `mount/2` of a `Hob.Window`: the arguments and the socket

- Date: 2027-01-01
- Status: accepted (GenericJam/hob#83)

## Context

`mount/3` had a session between the arguments and the socket, as in LiveView and in mob. There a session is
what the browser brings along. A window has none: hob had an option `:session` of `Hob.Windows`, a map
that every window got, and nobody used it but hob's own tests. Everybody else wrote `_session`.

`Hob.Window` is in no release yet, so now it costs nothing.

## Decision

- **`mount(args, socket)`.** The option `:session` is gone.
- **`mount/3` in a `Hob.Window` is a compile error** that shows the right form. Without it the window would
  open with its arguments for assigns, and the callback would never run.

## Consequences

- What is the same for every window comes from where the app keeps it: its config, a module, a process.
- A screen moved over from mob loses one argument. The compiler says where.

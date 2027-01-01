# The app says once who it is, in a module of its own

- Date: 2027-01-01
- Status: accepted; built in `Hob.Windows` (`use Hob.Windows`)
- Source: hob#67 and the table of 1 January on hob#83

## Decision

- **A module with `use Hob.Windows` has the app's name, ID and icon,** and starts its windows under its
  own name. Everybody knows the shape from `Ecto.Repo`. It is checked when it is compiled, a release has
  it without Mix, and the mix tasks find it among the app's modules.
- **Only `:otp_app` is required.** The name is made from it. Without an ID the app runs, and the log says
  once as it starts, in development only, which line to add. Nobody should have to own a domain to see
  a first window.
- **`com.example` is for examples.** `mix hob.doctor` warns of it: two apps with one ID are one app to the
  system.
- **`open:` lists the first windows,** in the order of `open/5`'s arguments. `start_link/1` returns once they are
  open, or with the error of the first that can't be. So an app that can't show anything doesn't pretend
  to run, and says why.
- **They open again when `Hob.Windows` is restarted,** with the arguments of the start. Windows opened
  later don't: what they show may be gone, and the supervisor only knows what it was given.
- **Options can stand in the app's config,** as with a Repo, mainly `native: Hob.Test.Native` for tests. The
  supervisor's win.
- `{Hob.Windows, native: ..., name: ...}` still works, for a script or a test.

Turned down:

- `config :notes, Hob.Windows, name: ..., id: ...`. One file less, but a wrong key is found when the app
  starts, and a mix task needs the config of the right environment.
- Name and ID in `mix.exs`. Mix isn't in a release.
- Opening the first windows in the background. The app would count as started while its only window fails.

## Consequences

- A window in `open:` can't use what the supervisor starts after `Hob.Windows`. It belongs last.
- A flow test (`mix hob.gen.flow_test`) starts the whole app again, since only one process can have the
  module's name.

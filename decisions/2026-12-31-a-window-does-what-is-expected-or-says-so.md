# A window does what is expected of it, or says so

- Date: 2026-12-31
- Status: accepted. `mount/2` and what the template expects are decided in #83 and come separately
- Source: GenericJam/hob#83, a blind test with seven models

## Context

Seven models wrote a to-do app without hob's docs, 14 times. None would have compiled, and some of
what they wrote was ignored without a word: options after `use Hob.Window`, and a `handle_event/3`.
With the docs all seven got there, and were held up where an error said `:redacted`.

## Decision

Where hob can do what everyone expects, it does. Where it doesn't, it says so by name.

- The options after `use Hob.Window` are the window's own. What it is opened with wins. Others stop the
  compiler.
- `use Hob.Window` imports what an author calls on a socket, by a list, so that a new function of
  `Hob.Socket` doesn't get into every window by itself. `new/2` stays out: a window never makes one.
  `Ecto.Query.update/3` and `Phoenix.Component` have the same names; the docs say what to leave out. Two of the 14 answers have an `update` of their own, both in a module that is no window. In
  a window, a function with the name and arity of an import is a compile error where it is called, as in
  LiveView.
- A window's name is any term, as a tag is. An integer isn't: `close/3` and the others would take it for
  a window's ID.
- A window's arguments are a map. A keyword list in their place raises: it is most often meant as options,
  and `title:` ended up in the assigns without a word.
- Callbacks of LiveView, GenServer and `Hob.View` that nothing would call stop the compiler, with the
  form to write: `handle_event/3`, `handle_window_event/3`, `handle_params/3`, `handle_call/3`,
  `handle_cast/2`, `handle_continue/2`. Only public functions: a private `handle_event/3` that
  `handle_info/2` calls is the author's own. So is one that another behaviour of the module declares,
  but not GenServer's, which nothing would call. A `defdelegate` and a default argument that make such a
  function are refused too, and one that a later `@before_compile` adds isn't seen: both are too rare to
  be worth more code.
- The log tells failures in full where `:dev_warnings` is on, by default wherever Mix runs outside `:prod`.
  It is the switch that was there for what only the developer needs, and this is that.
- What an app's code is given has one shape in every mode: what `open/5` returns, and the reason
  `terminate/2` gets. Only an exception's message is filled in where `:dev_warnings` is on. Code that
  matches on a reason then can't pass its tests and fail in a release. This record first had it the other
  way, with a warning in the docs.

`handle_info/2` stays (`2026-12-30-native-input-arrives-in-handle-info.md`).

Turned down:

- A compile error for `init/1` or a `menu/1` too: both are good names for a function of one's own.
- A switch of its own for the reasons. Nobody would want the warnings without them.

## Consequences

- A text in a reason, as in `{:error, "no display"}`, is in the log in development and not in what
  `open/5` returns. An app that wants to match on it returns atoms from `mount/3`.
- The log of a developer can hold what they typed. Assigns, messages and an event's value stay out of it
  unless an exception quotes them.
- Each process that reports carries the switch in its dictionary (`Hob.Window.CrashReport.show_reasons/1`).
  One that nobody told reports as in production.

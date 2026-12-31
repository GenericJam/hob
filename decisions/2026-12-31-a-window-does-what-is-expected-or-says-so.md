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
- `use Hob.Window` imports all of `Hob.Socket` that takes a socket. `new/2` stays out: a window never
  makes one. Two of the 14 answers have an `update` of their own, both in a module that is no window. In
  a window, a function with the name and arity of an import is a compile error where it is called, as in
  LiveView.
- A window's name is any term, as a tag is. An integer isn't: `close/3` and the others would take it for
  a window's ID.
- A window's arguments are a map. A keyword list in their place raises: it is most often meant as options,
  and `title:` ended up in the assigns without a word.
- Callbacks of LiveView, GenServer and `Hob.View` that nothing would call stop the compiler, with the
  form to write: `handle_event/3`, `handle_window_event/3`, `handle_params/3`, `handle_call/3`,
  `handle_cast/2`, `handle_continue/2`. Only public functions: a private `handle_event/3` that
  `handle_info/2` calls is the author's own.
- Failures are told in full where `:dev_warnings` is on, by default wherever Mix runs outside `:prod`. It
  is the switch that was there for what only the developer needs, and this is that.

`handle_info/2` stays (`2026-12-30-native-input-arrives-in-handle-info.md`).

Turned down:

- A compile error for `init/1` or a `menu/1` too: both are good names for a function of one's own.
- A switch of its own for the reasons. Nobody would want the warnings without them.

## Consequences

- A reason from `Hob.Windows.open/5` is another term in production. Code that matches on text in it works
  in tests and not there. The docs say so.
- The log of a developer can hold what they typed. Assigns, messages and an event's value stay out of it
  unless an exception quotes them.
- Each process that reports carries the switch in its dictionary (`Hob.Window.CrashReport.show_reasons/1`).
  One that nobody told reports as in production.

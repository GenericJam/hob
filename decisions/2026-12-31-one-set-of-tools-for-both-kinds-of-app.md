# One set of tools for both kinds of app

- Date: 2026-12-31
- Status: accepted; built, and tried on Linux (X11) only
- Source: #66, #17

## Context

`Hob.Inspector`, `mix hob.inspect`, the MCP server, flows and traces look at an app through one
process, its `Hob.Runtime`: about 25 functions, each a call to that process. An app of
`Hob.Window`s has none. It has a `Hob.Windows` and a process per window, and its events and trees
go past every other process.

`Hob.Runtime` goes away (#17). The tools stay.

## Decision

**The seam is the calls the inspector makes already.** Nothing above them learns that there are two
kinds of app.

- `Hob.Windows` answers for its app, by its name or its process, wherever a runtime is asked for.
  It hands the calls it doesn't know itself to a helper, `Hob.Inspector.Windows`, which answers in
  the words of `Hob.Runtime`. The helper starts with the first question, or with the app under
  `HOB_INSPECT=1`. An app nobody looks at has none.
- **Windows tell observers** what they handled. A process that asked for it gets, from each window,
  the events, the assigns and the tree after every step, and any callback that failed. A window
  without observers does no work for it. The helper is one observer, a test is another.
- **A layout is matched with the very tree its frame drew.** The window's process tells observers the
  number the native side gave each tree, and the layout has that number. Without it a window that
  changes all the time could not be read. The helper keeps the trees of the last second.
- **The native side answers for what is on the screen**, with one optional function beside
  `Hob.Native`'s callbacks, that takes the requests `Hob.Display` has for tools: layout, input,
  pixels, frames. `Hob.Display.Native` and `Hob.Native.GPUI` share the code behind it.
- **Tests without a native side** use `Hob.Test.Native`, a `Hob.Native` that draws nothing. The
  window's process, the queue and the coordinator are the real ones. With
  `use Hob.Test, native: ...` the same window is drawn by GPUI in the test, and its own process
  handles what the pointer and the keys do.

Turned down:

- *A second inspector for windows.* Two copies of 4,500 lines drift apart in a week.
- *A behaviour with two implementations between the inspector and the app.* Every one of its
  functions would be a call to a process again. It can come when `Hob.Runtime` goes, as a rename.
- *Watching with `:sys` or tracing.* It sees messages and states, but not which event was handled
  or refused.
- *Calling the callbacks directly in a test.* Going back after an error, the order of events and
  requests to other windows are in the window's process. A test without it proves less than it says.

## What stays different

- A window has a name. The tools list it, and take it where they take an ID.
- A tag is any term. The tools show the tag, never the string it travels as.
- A window that is busy says so, with the state before its callback, and holds up no other.
- `close` asks `handle_close/1`.
- What these windows can't do yet (menus, file dialogs, the UI scale) the tools refuse by name.
- A test names the tag, `click(window, :save)`, and an element that can be clicked must have it. With
  a `Hob.View` any name was sent, whether an element had it or not. A callback that raises, or a UI
  event without a clause, fails the test: the window itself would only log it.

## Consequences

- When `Hob.Runtime` goes, its half goes, and the calls get a module of their own.
- An observer is sent all assigns after every step, and nothing slows a window down for it. That is
  for development and tests. With the busiest window of `examples/two_windows`, which draws in a tight
  loop, the helper keeps up.
- An app that has a `Hob.Runtime` and a `Hob.Windows` has two endpoints, as one with two runtimes does.
- The names, roles and states still come from what hob records of each element, not from the tree
  the system gets (#33).

## A test can only do what a person could

A test without a screen has the whole tree, also what is in a closed dialog. A test on that passes for an
app that can't open the dialog. So `Hob.Window.Shown` says what is shut, and `Hob.Event.Value` what each
element sends. An E2E test holds both to a real window. The rules are in Elixir, and not asked of the
native side, so that such tests need nothing native.

## Who knows what is a password

The native side marks an event that has what was typed into a masked field, and the mark goes with the
event to the tools and the log. Looking for the field in the window's tree was wrong: it can have
another tag, or be gone, when a slow window gets to the event. A developer's log says everything else in
full, but not this.

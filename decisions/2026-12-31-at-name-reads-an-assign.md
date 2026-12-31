# `@name` in `~HOB` reads an assign

- Date: 2026-12-31
- Status: accepted

## Context

`~HOB` looks like HEEx, but `@name` in it was Elixir's module attribute. In a blind test 7 models wrote
14 answers with a window in them, and all 14 had `{@name}`. That compiled with a warning, and the text on
the screen was empty. People who know Phoenix write the same.

## Decision

- **`@name` is `assigns.name` wherever an expression can stand in `~HOB`, as in HEEx.** It is never a
  module attribute, not even when the module has one of that name: a word that means one or the other
  depending on the module can't be read. `assigns.name` stays.
- **All expressions are parsed by one function** (`expression!/3` in `Hob.Template`), so no place can be
  forgotten. LiveView's own replacement is private and tied to its change tracking.
  `EEx.Engine.handle_assign/1` is public, but answers a missing assign with a warning and `nil`: an
  empty text again.
- **`@name` becomes a macro call, not `assigns.name` itself.** Where the macro is expanded it is known
  whether there is a variable `assigns`; without one it is a compile error that says what to write, and so
  is `@name` in a pattern. It calls a function that finds the value or raises. In a guard, where no such
  function can be called, it is `assigns.name`. A guard doesn't match when the name
  isn't there; in a `for` it raises `KeyError`, as Elixir does.
- **A name that isn't there raises `Hob.Template.MissingAssignError`, not `KeyError`.** The log of a
  `Hob.Window` withholds the message of a `KeyError`, which prints every value in the map. This one
  holds names only, so the log can show it.
- **A template with a variable `assigns` in scope counts as using it,** as in HEEx. `render(assigns)` with
  a static template causes no warning.

## Consequences

- A module attribute can't be read with `@` in `~HOB`. An app calls a function that returns it, or puts it
  in the assigns.
- `assigns.name` for a name that isn't there still raises `KeyError`, whose message a window's log
  withholds.
- In `quote`, `@name` becomes the macro call too, so code that is used elsewhere needs
  `require Hob.Template`. HEEx puts `assigns.name` there.
- `^@name` in a pattern gets Elixir's own error, because macros such as Ecto's read the pin.
- `dbg(@name)` shows the macro call, `Hob.Template.__assign__(:name)`, beside the value.
- `fn assigns -> @name end` works without a variable `assigns` around the template. HEEx refuses it.
- `@count -1` is Elixir's way to set an attribute, here as in HEEx. Write `@count - 1`.

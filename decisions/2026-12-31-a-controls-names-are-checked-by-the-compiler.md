# A control's names are checked by the compiler

- Date: 2026-12-31
- Status: accepted

## Context

A wrong attribute on a lowercase tag was a compile error, and on a control of `Hob.UI` it raised when the window
was drawn: in a branch that is seldom shown, perhaps at a user's. `~HOB` takes no `{@rest}`, so a template has every
name when it is compiled. But `Hob.Template` is in `hob`, and the controls are in `hob_components`, which `hob` can't
depend on.

## Decision

- **A module says what its controls take**, in `__controls__/0` (`Hob.Template.Control`). `Hob.Template` asks the
  module a tag calls, if it has the function. So a `hob_*` package can do what `Hob.UI` does.
- **Only what the template alone shows.** Unknown and missing attributes, events and slots, a slot given twice,
  content that a control wouldn't show or can't be without, and two names for one thing if both values stand in
  the template. `label={@label}` beside text is left alone, because `@label` may be nil. Any other value is a
  matter of drawing.
- **The names come from the schema**, as the check on drawing and the documentation do. `field/1` alone is written
  by hand, because it isn't in the schema.
- **A name that did nothing is refused, on purpose.** Drawing lost it without a word: `children=`, a tooltip's
  `text=`, `label=` of a menu's item, and most names on a slot. An `id` on a slot is accepted, because a test
  can find the element by it.
- **An event is listed once.** `:on_change` in a package's list stands for `phx-change` too, so no author can
  forget the apps with a `Hob.View`.
- **No other false alarm.** A test compiles every control with every name of the schema and compares the answer with what
  drawing says. It found two places where the schema and the drawing disagreed (`rich_text`, `tree`); the
  schema now says what drawing does. At first `paint` was given no required `id`, because the test called the function
  and didn't go on to what the native side takes. Now it does, and `paint` needs one.
- **The wording is that of the lowercase tags**, from the same code (`Hob.Schema.UnknownAttribute`).

## Consequences

- A template that only raised when drawn doesn't compile now.
- A template that calls a control by its module depends on that module at compile time, and is compiled again when
  the module changes, or anything it calls. One that imports it did already. For `Hob.UI` that is seldom. In an
  app, or a package under development, each change to what its own controls use compiles all their templates again.
- A control called as a function, `UI.table_row(%{...})`, is still checked when it is drawn.
- What depends on other attributes, such as `on_sort` for a table with a sortable column, is too.
- It costs about 40 ms for a template with 1,500 controls, which takes 6 seconds to compile.

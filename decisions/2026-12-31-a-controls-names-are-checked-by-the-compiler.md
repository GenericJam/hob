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
- **Names only.** Unknown attributes, events and slots, and missing ones. A value may be known only when the
  window is drawn, and stays a matter of that.
- **The names come from the schema**, as the check on drawing and the documentation do. `field/1` alone is written
  by hand, because it isn't in the schema.
- **No false alarm.** A test compiles every control with every name of the schema and compares the answer with what
  drawing says. It found three places where the schema and the drawing disagreed (`rich_text`, `tree`, `paint`); the
  schema now says what drawing does.
- **The wording is that of the lowercase tags**, from the same code (`Hob.Schema.UnknownAttribute`).

## Consequences

- A template that only raised when drawn doesn't compile now.
- A template that calls a control by its module depends on that module at compile time, and is compiled again when
  the module changes. One that imports it did already.
- A control called as a function, `UI.table_row(%{...})`, is still checked when it is drawn.
- What depends on other attributes, such as `on_sort` for a table with a sortable column, is too.
- It costs about 20 ms for a template with 1,500 controls, which takes 6 seconds to compile.

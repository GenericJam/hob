# A test names an element by keywords
- Date: 2027-01-02
- Status: accepted

## Context

Fourteen answers of models that had no documentation tested a to-do window. One of their 62 lines worked. They
wrote `click(window, "#add")`, `click(window, "Add")` and `has_element?(window, "#status", "Saved")`, as in
`Phoenix.LiveViewTest` and its like. Of seven that had the documentation nearly all wrote a helper for
`find!(tree(window), id: id)`. And `find(window, id: "add")`, with the window in place of its tree, gave `nil`
whatever was there, so `refute find(window, …)` always passed.

## Decision

- **One kind of name, in every helper:** the keywords `find!/2` always had, and `text:`. Not CSS selectors beside
  them: two ways to name one element have to be learned, explained and kept alike, and a selector would promise
  classes and nesting. A string that looks like one raises and says what to write.
- **`text:` is a part of what an element says,** as in LiveViewTest, or a regex. A text is also in all that is around
  it, so the innermost is meant; for `click`, `change` and `submit` the innermost that has the event. So the text
  in a row clicks the row, and "Delete" in it the button.
- **Several that fit are an error,** with a list, also for `find!`. The first of three "Delete" buttons would be a
  guess. `find` and `all` are for looking, and take what there is.
- **`text:` and `has_element?` go by the screen.** The content of a closed dialog is in the tree. A test that a
  click opens the dialog would pass without the click. `find!` with `id:` still finds it.
- **A list of keywords is always a name,** also for an app with the tag `[sort: :name]`. That one clicks
  `on_click: [sort: :name]`.
- **The words of other libraries raise and name hob's.** They are defined at the end of a module with
  `use Hob.Test`, and only if it neither has nor imports a function of that name: an import would clash with a
  test's own `element/2` or `type/3`, and two of the seven had such a one.
- **`open_window!` returns the window,** not `{:ok, window}`. It raises like the other helpers.

## Consequences

- `Hob.Test` has hidden functions that only raise. `Hob.Test.OtherWords` is the list. It has what
  LiveViewTest has and what several authors wrote, and isn't meant to grow with every guess.
- With `import Hob.Test` alone they clash with a test's own. Only `use Hob.Test` is documented.
- `{:ok, window} = open_window!(…)` is Elixir's own match error. It shows the window, and hob can't add to it.
- Menu items and shortcuts are still clicked by their tag only. A button "Save" and a menu item "Save" are in one
  window often, and would always be two that fit.
- The helpers for a `Hob.Application` take the names of events, as before.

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
- **A name no element can have raises,** and a value of another kind too: `txt:`, `id: :save`, `disabled: "true"`. They
  found nothing, and `refute has_element?(window, …)` passed whatever was there. The schema knows the names. An
  integer for an id is compared as the text a template makes of it. `type: :button` for a `<UI.button>` isn't refused:
  there may be both.
- **Several that fit are an error,** with the first five, also for `find!`. The first of three "Delete" buttons would be
  a guess. `find` and `all` are for looking, and take what there is. One that says exactly the text is meant before
  "Save as" for "Save", as a person would read it. The price: if "Save" is gone, "Save as" is clicked. A regex is
  strict.
- **`text:` and `has_element?` go by the screen.** The content of a closed dialog is in the tree. A test that a click
  opens the dialog would pass without the click. `find!` with `id:` still finds it. What the pointer makes visible
  counts, by `id:` and by `text:`: a person gets at it.
- **A click by the text of a checkbox, a tab or a dialog's trigger raises and names `change/3`.** The row around it would
  have got the click, which in a window the control takes. But a button "Search" beside a field "Search" is clicked:
  a field counts only if nothing else with those words has an `on_click`, or if it is in something clickable.
- **In a drawn UI a click by a text goes to the nearest element with an `id` around it,** up to the one with the click.
  Further out is another element. `bounds` and `focus` don't look around: where the row is isn't where its text is.
- **A list of keywords is always a name,** also for an app with the tag `[sort: :name]`. That one clicks
  `on_click: [sort: :name]`.
- **The words of other libraries raise and name hob's.** They are in `Hob.Test.OtherWords`, and defined at the end of a
  module with `use Hob.Test`, if it neither has nor imports a function of that name. `Hob.Test` has none of them: the
  test `hob_new` writes has `import Hob.Test` and an `element/2` of its own, and wouldn't compile.
- **`find` and the like stay in `Hob.Tree`,** for the same reason: that test imports them from there.
- **`open_window!` returns the window,** not `{:ok, window}`. It raises like the other helpers.

## Consequences

- `Hob.Test.OtherWords` has what LiveViewTest has and what several authors wrote, and isn't meant to grow with every
  guess. An `import` of such a name inside a `test` or `describe` clashes, and needs `except:`.
- A control of another package is known by its `Hob.Schema.Provider`, or by being in the tree.
- `{:ok, window} = open_window!(…)` is Elixir's own match error. It shows the window, and hob can't add to it.
- Menu items and shortcuts are still clicked by their tag only. A button "Save" and a menu item "Save" are in one
  window often, and would always be two that fit.
- The helpers for a `Hob.Application` take the names of events, as before.

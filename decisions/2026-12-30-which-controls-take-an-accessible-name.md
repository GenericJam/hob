# Four controls take an accessibility_label

- Date: 2026-12-30
- Status: accepted
- Source: #30, #9

## Context

In a list, every row can have a "Delete". A screen reader then says "Delete" for each of them, and
nothing says which. `UI.button` had no way to give another name than the label it shows.

The first idea was that every control takes `accessibility_label`.

## Decision

`UI.button`, `UI.checkbox`, `UI.switch` and `UI.sidebar_item` take an `accessibility_label`. It
replaces the label they show, for screen readers and in the inspector. An empty one is refused,
because the control would have no name.

These four show their `label`. An input, select, slider, list, tree or table doesn't: its `label` is
only the name already. A second name there would leave two attributes for one thing.

## Consequences

- A new control that shows its `label`, and is named by it, takes `accessibility_label` too.
- A new control that shows only an icon needs a `label`, which is then only its name.
- hob can't check that the name contains the words shown, which people who control the computer by
  voice need. The guide says so.

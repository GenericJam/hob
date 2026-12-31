# Places and keys come in a map, and an old place is left out

- Date: 2026-12-31
- Status: accepted; built (GenericJam/hob#63, row 6)
- Follows: `2026-12-31-on-and-the-event-name-its-message.md`

## Context

The pointer, an element's place, a scroll position and keys are facts about what happened, not
something the user entered. A `Hob.View` gets some as a map, a key as a bare string, and a place with
the element's ID and the name of its coordinate space.

These also come fast. A list that takes 300 ms to load its rows gets a new range for each step of the
wheel meanwhile. Handled one by one, it would load every place that was only passed.

## Decision

- **They bring `info`, a map.** So does a range. The rule for the third element is now: a map of facts is
  `info`, and what the user entered or chose is itself.
- **A key is `%{key: key}`**, not a string, so that the keys held with it can be added later without a new
  shape. The native side doesn't tell them today.
- **`on_bounds`, not `on_bounds_change`.** It also comes when the element is first drawn, and nothing
  has changed then. The ID and the coordinate space are left out: the tag says which element it
  was, and there is one space, that of the template.
- **Of a range, a place and a scroll position, only the newest that waited comes**, for each tag. That is
  done where native events are translated (`Hob.Native.GPUI.Events`), once for each time the queue is
  emptied. The rest keep their order. Moves of the pointer are replaced in the native queue already.
- **`on_pointer` and `on_bounds` need an `id`**, and are refused by name without one. The native side
  follows both by the ID.

Turned down: replacing them in the native queue. It would save a little memory while a window is
busy, but the rule would be in Rust, for both kinds of window, and a `Hob.View` never had it.

## Consequences

- Two elements with one tag for the same kind can lose each other's place. The guide says to give two.
- A window can't count how often something scrolled. Nobody asked for that.

# What a text surface tells a window

- Date: 2026-12-31
- Status: accepted; built (GenericJam/hob#63, row 14)
- Follows: `2026-12-31-on-and-the-event-name-its-message.md`

## Context

A `<text_surface>` keeps its text in a native `Hob.Text.Buffer` and reports six things of its own. A
`Hob.View` gets plain maps with the revision beside them, and turns some into structs by hand.

## Decision

- **They bring `info`, with the fact under its name and `:revision` beside it.** The revision is what an
  app needs to see that a place is out of date, so it stays.
- **The facts are structs of `Hob.Text`** (`Hob.Native.GPUI.TextEvents`). A transaction that was told can
  be given to `Hob.Text.Buffer.transact/2` for another copy of the text, once its base revision is that
  copy's.
- **An edit is a `:transaction` and not a `:change`.** After a change the window's answer decides what the
  control shows. A buffer has the edit already, so nothing can be refused, and the value would be the
  whole text, sent again for each key.
- **Shorter names for the places:** `on_caret` for `phx-geometry-change`, `on_geometry` for
  `phx-range-geometry-change`, as it goes with `geometry_ranges`, and `on_hit` for `phx-hit-test`.
  `on_ranges` was turned down: one letter from `on_range`, which a list sends.
- **Selections and places are left out when a newer one waited**, as a list's range is. Transactions never.

## Consequences

- Every event of the schema has an attribute now, and a test says so. A new one without a line in
  `Hob.Event.Tag` fails it.
- An app that keeps its text only in the buffer can still ask it for everything (`Buffer.snapshot/1`).

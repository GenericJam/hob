# on_ and the event's name are its message

- Date: 2026-12-31
- Status: accepted; built for the events that bring a plain value (GenericJam/hob#63, row 1)
- Follows: `2026-12-30-native-input-arrives-in-handle-info.md`,
  `2026-12-30-a-click-brings-the-keys-held.md`

## Context

A `Hob.Window` heard of clicks and changes. The controls send 13 more kinds of event with a plain
value. `Hob.View` knows them as `phx-submit`, `phx-range` and so on, with a map as the payload. The
native side doesn't keep them apart: opening a row, unfolding a branch, sorting and choosing a cell
all come as a change, and Enter in a dialog as a click. A view tells them apart by the event's name.
A window has only the tag, and a tag is any term.

## Decision

- **`on_NAME={tag}` arrives as `{:NAME, tag, value or info}`, without exception.** Knowing the
  attribute is knowing the message.
- **The string that stands for a tag has the kind of event in it** (`Hob.Event.Tag`), so the native side
  needs no change, and two attributes with the same tag on one element stay apart.
- **The names are those of `phx-`**, so that code moves over by a rule and not by a list.
- **A value is what it was in a `Hob.View`.** A range stays `%{first: first, last: last}` without `last`,
  because `offset` and `total_count` of the same lists count that way. It isn't an Elixir range, which
  includes its end. A cell stays `[row_id, column_id]`.
- **Three bring `info` and nothing in it yet:** confirm, focus and blur. There is no value to give. A view
  is given the element's ID on focus; it is left out, because the tag says which one it was.
- **A control without the event it is for is refused**, as a dropdown menu with items and no `on_select`.

Turned down:

- **One `:change` for all of them**, told apart by the tag. After a change a frame is always sent, because
  a field may be holding an edit back. None of these holds anything back.
- **Confirm as a submit.** A submit brings a text. A dialog has none, and one message would have two shapes.
- **Shorter names**, as `:open` for activate or `:cell`. They would be a second vocabulary beside `phx-`.

## Consequences

- A new kind of event is one line in `Hob.Event.Tag`, once the native side sends it. A test names those
  that are still missing.
- An event's string is longer than a name, and can't be read. Tools have to decode it.
- `phx-toggle="fold"` worked in a window too, and arrived as `{:toggle, "fold", id}`. It is refused now: see
  `2026-12-31-the-compiler-says-what-to-write.md`.

# One drop and one copy, whatever sends them

- Date: 2026-12-31
- Status: accepted; built (GenericJam/hob#63, row 10)
- Follows: `2026-12-31-on-and-the-event-name-its-message.md`

## Context

A `Hob.View` has two sets of names for dragging: `phx-item-drag-start`, `-over`, `-end` and `phx-item-drop`
for something of the window's own, and `phx-drag-enter`, `-move`, `-leave` and `phx-drop` for files of
another program. It has two for a text that was copied, `phx-clipboard-write` and `phx-copy`. Which one
applies follows from the element. The payloads differ too: a list for the first, a struct for the second.

## Decision

- **An author writes `on_drop` and `on_drag_over` for both**, and `on_copy` for both. `Hob.Event.Tag` gives
  the native name for the type of the element.
- **What was dropped is told by the key**: `%{drag_id: id, side: side}` or `%{paths: paths, x: x, y: y}`.
  An element takes one or the other, never both.
- **`on_paste` and `on_file`** in place of `phx-clipboard-read` and `phx-file-read`: what the user does,
  not what the system does. Paste brings the text itself, or `nil`. A file is `{:ok, file}`,
  `:cancelled` or `{:error, reason}`, as Elixir code says it.
- **Left out: the session, the operation and the target's ID**, and the coordinate space. The tag
  says which element it was. A session ID told a late move from one of the next drag; the queue of a
  window keeps the order, so there is no late one.
- **`side` is an atom**, `:before` or `:after`.
- **A drop target without `on_drop`, `clipboard_text` without `on_copy` and the reverse, and
  `on_drag_start` without a `drag_id` are refused by name.** Each would do nothing.

Turned down:

- **`on_drop_files`** beside `on_drop`. `UI.drop_target` takes nothing else, so the name would only
  repeat the element's.
- **Any term as `drag_id`**, as with tags. It is also the text under the pointer when there is no
  `drag_label`. The tag of `on_drag_start` can hold the term.

## Consequences

- The rule "write `on_` for `phx-`" doesn't hold for these. The table in the guide "Events of a window" does.
- A drag of more than 64 files, or with a path that isn't UTF-8, was refused without a word when this was
  written. `2026-12-31-dropped-paths-are-binaries-without-a-count.md` changed that, and what a paste brings.

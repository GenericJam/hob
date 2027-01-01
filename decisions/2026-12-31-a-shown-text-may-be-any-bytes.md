# A shown text may be any bytes, an ID may not

- Date: 2026-12-31
- Status: accepted; built, for a `Hob.Window` and a `Hob.View` (GenericJam/hob#63)
- Follows: `2026-12-31-dropped-paths-are-binaries-without-a-count.md`

## Context

Dropped paths come as they are, and on Linux a file's name needn't be UTF-8. The native side takes only
UTF-8. An app does the usual thing and shows `Path.basename(path)`: a `Hob.View`'s whole app ended, and a
`Hob.Window` kept its old picture. A line in the guide wouldn't have helped who hasn't read it, and the
one file with such a name is on the user's disk, not on the author's.

## Decision

- **A text that is shown may hold any bytes.** `\uFFFD` is drawn for what isn't UTF-8: in texts, labels,
  names for screen readers, placeholders, values of fields and titles of windows. It is done in one place,
  `Hob.Element.to_payload/1`, through which the trees of both kinds of app go.
- **What comes back or is compared must be UTF-8**: an `id`, a `drag_id`, the `value` of a choice, an
  event's name. With `\uFFFD` in it, two files could have one ID, and the app would be told of a file that
  isn't there. It raises `Hob.Element.RefusedError`, which names the attribute and never the value. A tag
  is any term, as before.
- **Paths, tags and payloads stay raw.**
- **`clipboard_text` must be UTF-8** as before: a path copied with `\uFFFD` in it would be a wrong one, and
  nobody would see it.

Turned down: doing it in the native code, where each attribute is read by itself; and refusing the frame,
which costs the user the picture for one file's name.

## Consequences

- A field with such a value shows and sends the text with `\uFFFD`. The user hasn't edited it, and no
  `:change` says so. Once it is edited, the app has the changed text, so a path belongs in the assigns
  beside the field.
- A path goes in the tag, which carries any bytes. An ID is a number or a hash of the path.

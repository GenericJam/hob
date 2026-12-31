# Dropped paths are binaries, and their number has no limit

- Date: 2026-12-31
- Status: accepted; built, for a `Hob.Window` and a `Hob.View` (GenericJam/hob#63)
- Follows: `2026-12-31-one-drop-and-one-copy.md`, and closes what it left open

## Context

A drop of more than 64 files, or with one path that wasn't UTF-8 or was longer than 4 KiB, was refused, and
nothing said so. Somebody who drops 3,000 photos saw nothing happen. A paste of more than 1 MiB looked like
an empty clipboard.

On Linux (X11) it was worse below that. GPUI read the first 4 KB of the list the file manager gives: about
60 files came, the last with its name cut off. A list a toolkit sends in pieces, as it does with a long
one, came not at all. A drop before the list was there was forgotten.

## Decision

- **A path is a binary, byte for byte as the system has it**, as a tag in `Hob.Menu` may be. The name of a
  picked file too.
- **No limit on the number of files or the length of a path.** One on the size, because an event is held and
  copied a few times on its way: 16 MiB for all paths of a drop, and for the text of a paste.
- **More than that is told:** `{:drop, tag, %{refused: :too_large}}` and `{:paste, tag, %{refused: :too_large}}`,
  `refused` in the payload of a `Hob.View`, and a warning in the log. It is the same event, so whoever takes
  drops hears of it without asking for a second one.
- **A paste brings `%{text: text, paths: paths}`.** Copied files came as one text with nothing between the
  names.
- **GPUI's X11 client is patched** to read the whole list, also in pieces, and to keep a drop that comes
  before it (`compat/gpui_platform_linux/PATCHES.md`).

Turned down: `{:drop_refused, tag, reason}`. It would be the one message without an attribute of its name.

## Consequences

- A path can't be shown as it is: a text must be UTF-8. The guide says how.
- The paths of a drag are read once, when it comes over the target, and not at each move.
- Still not taken on Linux: files copied in a file manager come as a text, since GPUI's X11 clipboard
  doesn't ask for a list of files.

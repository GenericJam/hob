# Dropped paths are binaries, up to 100,000 of them

- Date: 2026-12-31
- Status: accepted; built, for a `Hob.Window` and a `Hob.View` (GenericJam/hob#63). What it says of copied files
  on Linux and of Wayland is superseded by `2027-01-02-linux-gives-copied-files-too.md`
- Follows: `2026-12-31-one-drop-and-one-copy.md`, and closes what it left open

## Context

A drop of more than 64 files, or with one path that wasn't UTF-8 or was longer than 4 KiB, was refused, and
nothing said so. Somebody who drops 3,000 photos saw nothing happen. A paste of more than 1 MiB looked like
an empty clipboard.

On Linux (X11) it was worse below that. GPUI read the first 4 KB of the list the file manager gives: about
60 files came, the last with its name cut off. A list a toolkit sends in pieces, as it does with a long
one, came not at all. A drop before the list was there was forgotten.

## Decision

- **A path is a binary, and hob changes nothing in it**, as a tag in `Hob.Menu` may be. The name of a
  picked file too. What GPUI hands over differs: byte for byte on X11; on macOS a name that is no
  valid text comes changed; on Windows it is left out; a drag over Wayland with such a name that isn't
  escaped isn't taken.
- **No limit on the length of a path.** One on the size, because an event is held and copied a few times on
  its way: 16 MiB for all paths of a drop, and for the text of a paste. And 100,000 files, because a short
  name takes many times its bytes in memory: 16 MiB of them can be over two million. (This record first had
  no limit on the number, and its file is still named so.)
- **More than that is told:** `{:drop, tag, %{refused: :too_large}}` and `{:paste, tag, %{refused: :too_large}}`,
  `refused` in the payload of a `Hob.View`, and a warning in the log. It is the same event, so whoever takes
  drops hears of it without asking for a second one.
- **A paste brings `%{text: text, paths: paths}`.** Copied files came as one text with nothing between the
  names.
- **GPUI's X11 client is patched** to read the whole list, also in pieces, and to keep a drop that comes
  before it (`compat/gpui_platform_linux/PATCHES.md`).
- **The other program is hostile until proven otherwise.** Any program can send any window any message on
  X11. So the limit holds where the bytes come in: 16 MiB of the list are read and no more, and then the
  window is told `:too_large` and the source that nothing was taken. The list has 10 seconds to come, by a
  timer that runs only meanwhile. Each drag gets its list on a window made for it, which goes with the
  request, so a late answer to the one before finds nothing. Only `text/uri-list` is a list of files;
  a text with a `file://` line isn't.

Turned down: `{:drop_refused, tag, reason}`. It would be the one message without an attribute of its name.

## Consequences

- A path is shown as it is: `2026-12-31-a-shown-text-may-be-any-bytes.md`.
- A list from a source that needs more than 10 seconds isn't taken. The log says so.
- While a list comes in, each piece is one question to the X server on the thread that draws, for at most
  what is left of the 16 MiB. A server that doesn't answer holds that thread, as with everything GPUI asks.
- The paths of a drag are read once, when it comes over the target, and not at each move.
- Still not taken on Linux: files copied in a file manager. GPUI's clipboard, on X11 and on Wayland, doesn't
  ask for a list of files; their names come if the file manager offers them as a text too.
- GPUI's Wayland client reads a drag's list without a limit on its size, off the thread that draws and
  gives up after 4 seconds in which nothing came. The limit of 16 MiB holds for what reaches the app.

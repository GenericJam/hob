# Linux gives copied files too, and every list of files has limits

- Date: 2027-01-02
- Status: accepted; built. Run on X11, not on Wayland (GenericJam/hob#100)
- Follows: `2026-12-31-dropped-paths-are-binaries-without-a-count.md`, and supersedes what that says of copied
  files on Linux and of Wayland

## Context

GPUI's clipboard on Linux asked for a text or a picture, never for files. Who copied files in a file manager
pasted their names at most. A list of files dropped over Wayland was read without a limit, and not at all if
it had a name that isn't UTF-8 and isn't escaped.

## Decision

- **The clipboard is asked for `text/uri-list`, and for no other format of files.** File managers offer it
  beside their own, such as `x-special/gnome-copied-files`. Those also say whether the files were cut, which
  macOS and Windows don't tell either.
- **Files come first, with the text beside them,** as on macOS. A field takes the text. A picture beside files
  isn't read.
- **A list without a file of this computer is none.** A browser gives the address of a page so. The text or the
  picture comes then, as before.
- **One parser and one set of limits** for dropped and copied files, on X11 and on Wayland: 16 MiB, 100,000 files,
  10 seconds (`compat/gpui_platform_linux/src/linux/file_list.rs`).
- **Copied files without a text are names on lines** where only a text is taken. GPUI put nothing between them.

## Consequences

- A paste holds the thread that draws while the other program answers, as it did for a text. One that
  offers files and never gives them costs 4 seconds more than before, one that sends them in crumbs 10.
- An app still can't put files on the clipboard. That needs an attribute in hob, on all systems.
- A file manager in a sandbox may offer files by a portal only
  (`application/vnd.portal.filetransfer`). Those aren't read.

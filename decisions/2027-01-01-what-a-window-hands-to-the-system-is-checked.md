# What a window hands to the system is checked

- Date: 2027-01-01
- Status: accepted (hob#169)
- Adds to: `2026-12-31-a-file-dialog-answers-with-a-tag.md`

## Context

A `Hob.Window` had no way to open a link or a file, or to show one in the file manager. `Hob.Display.Native`
has three functions for it, which answer before anything has happened, and hand over whatever they get. A
link in a text somebody else wrote can reach any program that has registered a scheme, and "open" on a
program starts it.

## Decision

- **`open_url/3`, `open_file/3` and `show_file/3`**, what is opened first and the tag as an option. Most apps
  don't need the answer. With a tag it is `{:open_url, tag, :ok | {:error, reason}}`; an `:ok` needs no
  clause. Without one a failure is logged, in production without the link or the path.
- **Only `https`, `http` and `mailto`**, and others the app names. `data`, `file`, `javascript` and
  `vbscript` never.
- **No programs, unless `programs: true`**: by the ending of the file the path leads to, and on Linux and the
  Mac by how it begins if it has the x bit. The x bit alone says nothing: on a drive formatted for Windows
  every file can have it.
- **A refusal is an answer, a mistake raises.** A link can come from outside; a path that isn't full, or
  an unknown option, comes from the author.
- **Files are looked at beside the window.** A network drive that is gone can take minutes to say so. Only a
  callback that closes the window waits.
- **The same asked for within a second opens once**, and is answered once: a double click is one wish.
- **No shell.** The Mac has `NSWorkspace`, Windows `ShellExecuteW`, Linux the portal, and only without one
  `xdg-open`, which gets one argument.

Turned down: a raise for a refused scheme, which would crash a window over a text somebody sent.

## Consequences

- It is no protection against a hostile file. The lists of endings are never complete, and the file can be
  another one between the check and the opening.
- `:ok` says that the system took it. With `xdg-open` it only says that it started: the BEAM ignores
  `SIGCHLD`, so how a child ended can't be known. A shell around it could tell, and we use none.
- GPUI is patched on each system (`Platform::open_external`). Its own three calls answer nothing.
- A `Hob.View` keeps `Hob.Display.Native`, without these checks.

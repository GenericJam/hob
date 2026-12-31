# A file dialog answers with a tag

- Date: 2026-12-31
- Status: accepted; built. Tried on Linux against a portal made for the tests; not on macOS or Windows
- Source: hob#65, row 11 of #62

## Context

A dialog for files can be open for minutes. `Hob.Display.Native.prompt_path/4` answers with `nil` for a
dialog that was cancelled, for one the system couldn't show, and for a file whose name isn't UTF-8.

## Decision

- **`open_files/3`, `open_folders/3` and `save_file/3` on the socket**, sent after the frame like every
  request. The answer is `{:open_files, tag, answer}`, by the rule that the name of what was asked is the
  name of the message.
- **`answer` is `{:ok, paths}`, `:cancelled` or `{:error, reason}`.** Always a list, for one file too. Every
  dialog gets an answer while its window lives.
- **The window goes on meanwhile, and can have several open.** The tag tells them apart, so it can't be
  `nil`.
- **An answer goes only to the process that asked.** After a crash the new process doesn't know the
  question, and hears nothing.
- **A path is a binary**, as for a drop (`2026-12-31-dropped-paths-are-binaries-without-a-count.md`). On
  Windows a name that is no valid text is an error, since as text it would name another file.
- **`announce/3` has screen readers say a text**, polite unless told otherwise. It is the announcement
  that `Hob.Runtime.announce/4` makes.

Turned down:

- **One `ask_for_paths(socket, tag, mode: ...)`.** Saving takes other options than opening, and one
  function would have to say which go with which.
- **Waiting for the answer in the callback.** The window would stand still.

## Consequences

- hob can't close a dialog. On Linux one stays open after its window has closed, and its answer goes to
  nobody.
- On Linux a dialog that fails after it was shown reads as cancelled: GPUI doesn't tell them apart.
- GPUI can't limit a dialog to some types of file, nor say where one to open starts.

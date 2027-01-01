# A file dialog answers with a tag

- Date: 2026-12-31
- Status: accepted; built. Tried on Linux against a portal made for the tests; on GitHub's Mac and by hand on Windows 11 since 31 December 2026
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
- **An answer is all that was chosen or an error.** GPUI left out what has no path on this computer, so
  whoever chose three files could get two and nobody was told.
- **The dialog belongs to the window that asked**, not to the one that has the focus just then. On a Mac
  it is a sheet on it.
- **While a dialog of a kind and tag is open, another isn't shown.** A key that was held down for a second
  opened fifteen, and hob can't close one.
- **`types` are an aid and not a check**, because the system may let any file through.
- **`announce/3` has screen readers say a text**, polite unless told otherwise, as
  `Hob.Runtime.announce/4` does. Of several from one callback none is lost, and the assertive ones come
  first.

Turned down:

- **One `ask_for_paths(socket, tag, mode: ...)`.** Saving takes other options than opening, and one
  function would have to say which go with which.
- **Waiting for the answer in the callback.** The window would stand still.

## Consequences

- hob can't close a dialog. On Linux one stays open after its window has closed, and its answer goes to
  nobody.
- GPUI is patched on each system (`Platform::path_dialog`). Its own two calls know neither the window,
  nor types, nor a folder to start in, and on Linux they don't notice a portal that dies.
- A Mac shows no labels for types, and offers all of them together.

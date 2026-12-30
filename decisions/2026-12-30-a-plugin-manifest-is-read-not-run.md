# A plugin manifest is read, not run

- Date: 2026-12-30
- Status: accepted
- Extends: 2026-12-30-plugins-and-surfaces.md

## Context

mob evaluates `priv/mob_plugin.exs` with `Code.eval_file`, and one of its plugins calls mob_dev
from inside its manifest. mob's manifest also names functions with arguments for the framework to
call. hob reads manifests while the app starts and while it is packaged.

## Decision

The file keeps mob's look, one map in `priv/hob_plugin.exs`, but it is parsed and never evaluated.

- **Atoms** in it can only be the format's words, the plugin's application name and that
  application's modules (from its `.app` file). Not "any atom that exists already": what exists
  depends on what happens to be loaded, so the same file would pass or fail by circumstance.
- **`on_start` is a module**, not `{module, function, arguments}`, which could say
  `{System, :cmd, [...]}`. hob only ever calls a plugin's own modules.
- **Unknown fields are errors**, and every problem is reported at once.
- **A wrong manifest stops the app; a plugin that fails at run time doesn't.** The first is a
  mistake in the project, the second a fact about one machine. mob logs both or crashes on both.
- **A plugin has ten seconds to start.** The app waits for each plugin before it opens a window, so
  one that hangs would leave a person with an app that never appears. It is stopped and listed as
  failed, and `config :hob, :plugin_start_timeout` changes the limit. mob allows five, but desktop
  machines are more varied: old disks, virus scanners.
- **hob doesn't start plugin applications.** On a phone nothing else would; on a desktop they are
  ordinary dependencies that OTP has already started.

## Consequences

- A manifest can't compute anything, not even join two strings.
- A plugin's NIF, self-test and callbacks have to be in the package itself.
- Two plugins can't claim the same module, so only surface names and macOS keys can conflict.

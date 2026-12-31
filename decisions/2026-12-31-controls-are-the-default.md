# Controls are the default, the smaller native library a choice

- Date: 2026-12-31
- Status: accepted

## Context

The precompiled library comes with controls (`:gpui_component`) and without (`:vanilla`), and `:vanilla`
was the default. The first person to try hob from Hex copied the README's example, which has a button,
and got "argument error" (#71). `hob_native` depends on `hob_components` in any case, so its modules are in
every app, and nothing in Elixir says that the controls can't be drawn.

## Decision

- **`:gpui_component` is the default.** It costs about 5 MB of download.
- **The choice doesn't follow from the app's dependencies.** #71 suggested to look whether the app names
  `hob_components`. `hob_native` can't tell that from its own dependency on it, and the same source would
  load another library after an edit to a dependency list.
- **A host without controls names what it can't draw.** The tree is searched only after the library has
  refused it, so a render that works costs nothing more.
- **The README's example is tested as text**: `readme_test.exs` compiles it and clicks the button, and the
  consumer check for `:gpui_component` builds an app out of it without any configuration.

## Consequences

- An app that relied on the default and has no control downloads the larger library, or sets `:vanilla`.
- Building from source takes longer by default, because gpui-component is compiled too.

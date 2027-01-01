# The first window a reader sees is a `Hob.Window`

- Date: 2026-12-31
- Status: accepted

## Context

The README and the first guide began with `Hob.View`. Asked for an app
without having seen hob's docs, models wrote a `Hob.Window` with `{@name}` and `<.button>` (#83). It is where
hob is going, but it is tried on Linux (X11) only, and lacks menus and file dialogs.

## Decision

- **The README and the first guide begin with a `Hob.Window`**, written as people who know HEEx write it:
  `{@name}`, `<.button>`, lists of classes. No guide begins with a `Hob.View`. It stays described, after it.
- **Both say at once what `Hob.Window` lacks**, and name the other way for whoever needs it.
- **Their text is run as it stands**, `Application.start/2` included. `readme_test.exs` replaces only the
  screen. Its namesake under `e2e` clicks the README's window on a real one, and
  `mix hob.test.precompiled` makes a project of it.
- **A window on a library without controls names the control**, as a display does (`Hob.Native.GPUI`). The
  README says so, and its first window has buttons.

## Consequences

- The README on `main` shows what the last release may not have. It says from which version it holds, and
  links to the README of the release before. That note goes when the version is out.
- The learning examples in `apps/hob/examples/getting_started` are `Hob.Window`s. Three with a `Hob.View`
  are kept in `with_views`: the tests of the inspector, of screen readers on macOS and Windows, and of
  remote displays run them.
- The five guides about controls show a `Hob.Window` only. One sentence on how the names differ wasn't enough:
  files, the clipboard and drops have other names and other values in a `Hob.View`. Those stand in one part at
  the end of each guide, and `guides_test.exs` fails if one stands above it.
- The same test uses each guide's first window, compiles every shorter example, and looks at the attributes of
  the controls in them (`Hob.Maintainer.ControlAttributes`).
- The examples set no background, so they can be read in the light and in the dark theme.

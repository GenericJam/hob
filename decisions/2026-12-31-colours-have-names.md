# Colours have names, and the app is light or dark as the system is

- Date: 2026-12-31
- Status: accepted
- Source: #109

## Context

A window with `bg-white` stays white on a dark desktop. To follow it an app had to hear
`{:window, :appearance, :dark}`, keep it in its assigns and choose every class by it, and set the
theme of the components beside that. Nearly nobody does all of it, and the window in between has dark
buttons on white.

## Decision

- **An app of `Hob.Windows` follows the system without being asked.** `appearance: :light` or `:dark`
  fixes it, and `set_appearance/2` changes it.
- **Colours can be named, with shadcn's names.** Many people, and the models that write code for them,
  know `bg-background` and `text-muted-foreground`. `success`, `warning` and `info` are added, as the
  components have them.
- **A name travels to the native side and is looked up when it is drawn.** The tree holds
  `{:theme, :muted, 100}`. Turning dark needs no new tree, all windows change in the same turn of the
  native loop, and a window whose process is busy changes too.
- **There is one theme for the app**, as there is one in gpui-component. What is wanted is known
  before the first window opens, so none is ever drawn in the wrong mode. If `Hob.Windows` and a
  `Hob.Display.Native` both set it, the last one wins.
- **`{:window, :appearance, appearance}` says how the app is drawn**, not what the system is set to.
  It is for what has no name, such as a picture, and that has to go with the rest.
- **`card` is the background's colour** until an app gives it one, as in shadcn's default theme.
- **Every name with a `-foreground` keeps to 4.5 to 1** in both default themes, and `muted-foreground`
  on each surface. The test is beside the others in `theme_colors.rs`
  ([why](2026-12-30-text-in-the-default-themes-can-be-read.md)).
- **An app of `Hob.View` stays light until it says `theme: :system`.** Its windows were written for
  that.

Turned down:

- **Resolving names in Elixir.** Every window would have to render again, and between two windows,
  or before the first answer of a slow one, one would be light and the other dark.
- **Tailwind's colours turning by themselves** (`bg-white` black in the dark). Who writes white means
  white: a sheet of paper, the back of a picture.
- **A theme for each window.** gpui-component has one for the app, and dialogs, menus and tooltips
  take it from there.

## Consequences

- A window of `Hob.Window` written with fixed light colours, such as `bg-white` with text that has
  no colour, has light text on white on a dark desktop. `a11y_audit` with the appearance turned to
  dark finds it. `appearance: :light` keeps such an app as it was.
- Pictures, surfaces and colours given as numbers don't change. The guide lists them.
- The colours are in three places: gpui-component's theme, hob's table for a host without
  components, and `Hob.Theme` for tests. Tests compare them.

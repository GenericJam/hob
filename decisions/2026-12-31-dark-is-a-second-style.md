# `dark:` is a second style, chosen when the window draws

- Date: 2026-12-31
- Status: accepted
- Source: #109

## Context

[Colours have names](2026-12-31-colours-have-names.md) for most of what a dark app needs. The rest, an
amber notice, another picture, a wider border, needs a class for each mode, which people know from
Tailwind as `dark:`.

## Decision

- **An element with `dark:` has its whole style twice**, as it is in the light and as it is in the dark.
  `Hob.Tailwind` works out both, once for each text of classes.
- **The native side decodes such a tree twice**, and a window picks one of the two each time it draws.
  Turning dark needs no answer from the app, as with the named colours. Every class and every component
  works, because nothing behind the decoder knows of it.
- **A tree without `dark:` is decoded once, as before.** 1,000 rows with two texts each took 12 ms with
  this and 13 ms without, which is the same within what the measurement varies. With two
  `dark:` classes on each row it is 24 ms, on a thread that holds up no window, and encoding them in
  Elixir takes 16 to 17 ms in place of 15 to 17.
- **It asks how the app is drawn, not what the system is**, so `appearance: :light` turns it off.
- **In the dark the dark class wins, wherever it stands**, as in Tailwind, where variants come after
  plain classes. So `dark:p-2` also replaces `px-4`. A state is drawn over both.
- **`group` isn't taken**: an element would be a group in one mode only, and its members' classes would
  silently do nothing in the other. It is named as an unknown class.
- **What `style=` says holds in both modes**, as an inline style does in HTML.

Turned down:

- **Resolving in Elixir, with a new `render/1`.** A busy window would stay light, and the first picture
  would wait for the process to hear of the mode.
- **Merging a dark part into the style natively.** Each of some fifty fields, the states and what a whole
  does to its parts would need its own rule there, and every new class would have to remember it.

## Consequences

- A window with `dark:` keeps two trees. They differ in their styles only, so lists, fields and the focus
  stay as they are when the mode changes.
- What reads a tree in Elixir has to ask for a mode (`Hob.Theme.tree_in/2`).

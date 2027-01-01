# The outermost element fills the window

- Date: 2027-01-01
- Status: accepted (GenericJam/hob#83)
- Follows: `2026-12-31-a-class-makes-an-element-scroll.md`

## Context

One of 14 models wrote an outermost element with `p-4` and no `h-full`, and in it a list with `flex-1 overflow-y-auto`.
A browser would scroll the page. In hob the element grew with the list to 1,783 points in a window of 600,
nothing scrolled, and nobody was told.

## Decision

- **In a `Hob.Window` the outermost element is as wide and as high as the window,** each unless it has a size there.
  A window is filled by one thing, so this is what its author means. `h-auto` says otherwise, and `max-w-*` cuts it.
- **Not with a margin on that side.** It would be larger than the window by the margin.
- **The lines of a grid, or of what wraps, stay together** (`content-start`), unless it says something else.
- **Not a control or a button,** which would become as large as the window.
- **A `Hob.View` stays as it is.** Its windows were drawn without.
- **In development the log says once for each window if its content is larger and nothing around it scrolls:** by how
  much, and which element to give which class. It is the innermost one whose content alone doesn't fit, so a list
  and not the page around it, or its rows. It is named by its `id`, or by where it stands, never by a text in it.
- **The native side measures, and only if it was asked when the window was opened.** Each container says where its
  children are, without what scrolls, is cut off or is `absolute`, across and down each by itself. What stands in
  a control may be open over the edge, as in a popover, and doesn't count; the control does. In a release
  nothing is measured.
- **What is above the window is told apart.** In a column with `justify-end` or `justify-center` content that is too
  high reaches out at the top, where no scrolling gets to. So the advice is an element of its own that scrolls.

Turned down:

- **A window that scrolls by itself, as a page does.** A desktop window has a head, a foot and lists, and the whole of it
  moving is rarely meant. And where it is, `overflow-y-auto` on the outermost element says so.
- **The inspector's record of the layout** for the measuring. It notes every element in each frame and would make
  development slower than a release.

## Consequences

- A window with a background on its outermost element has it up to its edges now.
- A window that somebody makes very small is told of too, once.

# A class makes an element scroll

- Date: 2026-12-31
- Status: accepted (GenericJam/hob#83)

## Context

Of 14 answers by models that had read nothing about hob, 12 write `overflow-y-auto` or `overflow-auto` for a list.
hob had `<scroll>` for that, and the class did nothing. `<scroll>` without an `id` was known by its number in the
tree: an element that appeared before it sent it back to the top.

## Decision

- **The class turns on what `<scroll>` does**, on any element that lays out others. It is the same code, so wheel,
  touchpad, scrollbar, screen readers, the inspector and tests come with it.
- **`<scroll>` keeps what a class can't say**: steering (`scroll_request`, `scroll_to`, `scroll_top`), hearing of it
  (`on_scroll`), and the look of the bar.
- **Without an `id` an element is known by its place in the templates:** the function, and its number among those in
  it that scroll. Not the line, which every edit above would change, and with it the position while somebody
  works on the page. It is a hash, so no path and no name is in a release.
- **The place counts within the nearest element around it that has an `id`.** Rows of a `:for` nearly always
  have one. What is there twice even so is numbered, and the log asks for an `id`, once, in development.
- **A class behind a condition counts as one that scrolls**, so the element is the same one in both cases.
- **The wheel belongs to the inner one** of two until it is at its end.
- **A wheel turns up and down, or sideways.** What only scrolls the other way isn't moved by it, as in a browser, and
  the page around a wide table goes on. gpui would turn the one into the other.
- **Layout is left as it is.** A scrolling element needs no height of its own (as in CSS, its least height is 0), and
  a row with a height gives way.

Turned down:

- **An `id` as a must**, told by the compiler. Five of the twelve answers have none, and HTML needs none.
- **Rows that never give way.** A browser doesn't do that.

## Consequences

- Two elements from one place, without an `id` around either, can take each other's position when one goes.
- There is no scrollbar for sideways; it has an issue. Scrolling by keyboard:
  `2027-01-01-what-scrolls-answers-keys.md`.

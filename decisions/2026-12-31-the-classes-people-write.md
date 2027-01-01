# The classes people write

- Date: 2026-12-31
- Status: accepted (GenericJam/hob#83)
- Follows: `2026-12-31-the-compiler-says-what-to-write.md`, `2026-12-31-a-class-makes-an-element-scroll.md`

## Context

hob knew a part of Tailwind and warned of the rest. Much of the rest was there in GPUI, and our own examples had
30 classes, mostly `border-b` and `border-t`, that did nothing. Of what 14 models wrote who had read nothing about
hob, `overflow-y-auto` and `line-through` were missing in most.

## Decision

- **A class that is a mapping to something GPUI has, hob has.** Each is a row in the schema or a number in
  `Hob.Tailwind`, and goes through the same code as the others.
- **Names and sizes are those of Tailwind 4.** `shadow` and `rounded` moved a step between 3 and 4, and newer code has the
  names of 4. `rounded-sm` changes from 2 to 4 pixels for that.
- **`space-y` is a gap**, and makes a column of an element without a display. In CSS it is a margin on each child but
  the first, which a hidden child or a wrap upsets.
- **One border colour for an element.** GPUI has one. `border-t-red-500` keeps its warning.
- **A border without a colour takes the theme's `border` in a `Hob.Window`**, so it is seen in light and dark. A
  `Hob.View` keeps what it had: its windows were drawn without.
- **A text has one line, under it or through it**, as in CSS. `no-underline` ends a line that comes from around the
  element too, which in a browser it can't.
- **`underline` and the like may change in a state**, since they only paint. `italic` may not: it can make a text
  wider. Shadows may not yet: the focus ring is one, and two states that set it replace each other.

Left for later, each by itself: `uppercase` (the text itself has to change, and a screen reader needs the original),
`divide-y`, `ring`, gradients. Not in GPUI: letter spacing, `z-*`, `sticky`, `fixed`, `order-*`, transitions of any
property, rotation.

## Consequences

- In a `Hob.View` a border without a colour still isn't drawn, and with `border-b` nothing tells its author any more.
- Each element carries the new fields, whether it uses them or not. So a word in a style (`flex`, `hidden`) is a byte
  on the native side, its place in a list made from the schema (`hob_core::word`), and not a text of its own. An
  element's style is 832 bytes with that, 1,360 without, and was 1,056 before the new classes.

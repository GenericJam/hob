# The compiler says what to write

- Date: 2026-12-31
- Status: accepted (GenericJam/hob#83)
- Follows: `2026-12-31-a-controls-names-are-checked-by-the-compiler.md`,
  `2026-12-31-on-and-the-event-name-its-message.md`

## Context

Three things in a template were passed over, or refused without help:

- `phx-click="save"` in a `Hob.Window`. It worked: the event arrived as `{:click, "save", info}`. So an app
  could have both spellings, and whoever read it had to know that they are one.
- A tag of HTML was refused with its name alone.
- A class that hob doesn't know was logged in development, by the running app, and did nothing.

People and models that know LiveView and Tailwind write all three.

## Decision

- **One name for an event in each kind of app.** In a module that uses `Hob.Window`, `phx-*` is a compile error on
  lowercase tags and controls, and in one that uses `Hob.View`, `on_*` is. Both say what to write. The names
  listed in other errors are those that count there.
- **Any other module may be drawn by both.** A function component there can't know by whom, so it is refused when it
  is drawn: by `Hob.Window.Tree` with a `RefusedError`, by a view as before.
- **The attributes of one's own components are left alone.** They have any name their author likes, and `class` may
  be anything there. Only the names in `Hob.Event.Tag` are events: a package's own `phx-zoom` stays.
- **A component that stands in the module of the other kind is refused too**, though it worked. It goes into a module
  of its own. The message says so.
- **An unknown tag names the tags there are**, and for those of HTML what to write in place.
- **An unknown class in a template is a warning, not an error.** hob's list of classes grows, and the element is
  drawn without it. The message has what hob does instead, or the nearest class if it is very near. The log
  has the same words, from the same code (`Hob.Tailwind.UnknownClass`).
- **Only whole texts are looked at:** the attribute, the entries of a list, and the branches of `if`, `case`,
  `cond`, `&&` and `||`. What is joined from parts or handed to a function is left to drawing.
- **The setting `:unknown_classes` holds for the compiler too.** Without it the compiler warns in every
  environment, and the log speaks in development only, as before. `:error` holds for packages as well, whose
  templates an app can't change; `--warnings-as-errors` doesn't.

Turned down:

- **The nearest class whenever there is one.** `font-mono` is near `font-normal`, and `shadow` near `shadow-none`.
  Following that makes it worse.
- **Translating `phx-click` into `on_click`** in a window. It is what there was.

## Consequences

- An app with `--warnings-as-errors` doesn't compile with an unknown class. `config :hob, :unknown_classes, :keep`
  is the way out.
- The examples, guides and tests of this repository had 30 classes that did nothing, mostly `border-b` and
  `border-t`. They are gone, and what is drawn is the same. In one example and one guide `leading-6` became the
  `leading-[24px]` it was meant to be.

## Addition: a component gets what was written

A class in quotes was turned into a style while the template compiled, on a component of the app too. So
`<.card class="p-4">` had `@style` and no `@class`, and `<.card class={"p-4"}>` the other way round. Now only the
class of an element is turned into a style then, where nothing can tell the difference. A control of `Hob.UI` gets
its class as any component does, and its element turns it into a style when it is drawn. That costs a
lookup, for each class is kept.

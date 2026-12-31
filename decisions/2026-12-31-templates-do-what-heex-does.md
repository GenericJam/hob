# `~HOB` does what HEEx does, or says that it doesn't

- Date: 2026-12-31
- Status: accepted

## Context

In a blind test (#83) seven models wrote the same app twice each from one paragraph about hob, without
docs. They wrote HEEx. Of the 14 answers

- 14 had `{@name}` (see `2026-12-31-at-name-reads-an-assign.md`),
- 14 had `<.button>Add</.button>`, where hob wanted `label="Add"`,
- 10 had `<.button>` after `import Hob.UI`, which wasn't found,
- 9 had `class={["p-4", @on && "bg-red-500"]}`. The list was passed on, no style was applied and nothing
  was said. One model that had the docs saw it only in a screenshot.

What failed in silence cost the most. A compile error was put right at once.

## Decision

- **Where hob can do what HEEx does, it does.** Lists in `class`, imported components, text between the
  tags of a control. Hob's own way (`label=`) stays.
- **Where it doesn't, it raises and says what to write.** An attribute of a lowercase tag that hob doesn't
  know, or with a value of the wrong shape, raises now. The schema had the shapes, and only some features
  asked for the check.
- **`<.name>` is an ordinary Elixir call,** as in HEEx. So Elixir decides which function is meant. If a
  module defines a function it also imports, Elixir refuses the call. We turned down letting the module's
  own win: that would depend on whether it stands above or below the template.
- **The text between the tags becomes `label` in Elixir,** in `Hob.UI`. The native side, screen readers and
  the inspector see no difference. Both at once raise, because the control would draw both. An element
  between the tags still needs `label=`: the label would move in front of it.
- **Only a control that shows its label takes it from there:** button, checkbox, switch, sidebar item, table
  column and separator. For `UI.input` or `UI.select` the label is a name for screen readers, and
  text there would look like the value. They raise.

## Consequences

- An app with a mistyped or useless attribute on a lowercase tag raises where it ran before.
- An `id` has to be text also on a lowercase tag. We didn't turn numbers into text: events and tests
  would then hear another id than the app wrote.
- Attributes can't be spread, and EEx blocks and `:let` aren't there. Each is a compile error.

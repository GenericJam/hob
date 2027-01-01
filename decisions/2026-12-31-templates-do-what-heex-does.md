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
- **Where it doesn't, it says so, and as early as it can.** The names of attributes are known when a template
  is compiled, so a wrong one on a lowercase tag is a compile error: no app in use loses its window
  over a name. What only shows when it is drawn raises then: a value of the wrong shape, or an
  element made by hand.
- **The checks of an attribute name the kind of its value, never the value.** A `Hob.View`'s errors go to the
  log as they are. Some older messages of `Hob.UI` still have the value.
- **White space follows HTML's rule,** worked out in one place (`Hob.Template.Text`). A space joins the text
  before it, because a child of its own would take a gap in a flex row. Beside an element it is dropped,
  as a browser does at the edge of a flex item, so layouts stay as they were. `<text>` and `<span>`
  keep it, because words run on there.
- **`false` between the tags is "false",** as in HEEx. We could have left it out, as `class` does, but the
  same template would then mean two things.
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

- An app with a mistyped or useless attribute on a lowercase tag doesn't compile where it did before.
- An integer is an `id`, as its text. Floats, atoms and tuples raise: their text is not what anyone expects.
  The attributes that name an id follow the same rule. `Hob.Schema` lists them by name, because to
  their type they are text.
- An `<%= %>` inside `<!-- -->` isn't run. HEEx runs it, because its comment reaches the browser.
- `<.name>` for a function that a `@before_compile` hook defines is refused if the `use` that sets the hook
  stands below the first template. Put it above, as everyone does.
- Attributes can't be spread, and EEx blocks and `:let` aren't there. Each is a compile error.

# Several elements at the root of a template
- Date: 2027-01-02
- Status: accepted

## Context

Of fourteen models that wrote an app without documentation, four put a menu bar or a second `<div>` beside the first at the
root of a `~HOB`. HEEx takes that. hob refused it, without a line. A `:for` or a `<template>` at the root did compile, and gave
a window a list that was never encoded: nothing was drawn and nothing was told.

## Decision

- **A template with several nodes at its root returns a list,** as one with `:for` at its root did. It always does, also when an
  `:if` among them gives nothing.
- **Around what `render/1` returns comes one `<div class="flex flex-col">`.** It fills a `Hob.Window`, as its outermost element
  does. A column and not a block, and a root with `h-full` may get smaller than what is in it: so below a menu bar it takes
  what is left. In a browser it would be as high as the window, and its end out of sight.
- **In a function component nothing comes around them.** They are children of the element the component stands in.
- The `<div>` is in the tree and in the inspector, as it is on the screen. The message about content that doesn't fit doesn't name
  it, since nobody wrote it.

## Consequences

- A component called by itself returns an element or a list. `Hob.Tree` looks through both.
- Whoever wants a row at the root writes the `<div>`.

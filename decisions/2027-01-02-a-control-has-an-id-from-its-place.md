# A control without an id has one from its place
- Date: 2027-01-02
- Status: accepted

## Context

The native side knows a control by its `id`: the focus, the text that is selected, an animation. hob made everybody write one, and
two of fourteen models that wrote an app without documentation didn't. In HTML a button needs none.

## Decision

- **The id is where the control stands:** the module, the function, and its number among the controls without an id there. Not
  the tag of its event: `on_click={{:set_open, !@open}}` would be another button after each click, and "Close" above and
  "Cancel" below, both with `:close`, would be one.
- **The number and not the line.** While developing, a line above would change the line, and who is typing in a field as the code is
  reloaded would lose the focus. The number changes only with such a control before it.
- **In a `:for`, a comprehension or a function component a hash of the tag is added,** as the same lines are drawn several times there.
  This is decided while compiling, by whether there is a variable beside `assigns`. Counting would change the first row's id
  as a second one comes. Where hob can't tell, as after `total = ...` before the `~HOB`, the tag is in it.
- **Two with the same are an error** with the place and the tag. To number them would give the second the focus of the first
  when that goes.
- **Nobody can write such an id.** It begins with `\h:`, and `Hob.Element.Name` writes an ordinary name that does so another way.
  No tag is in it in words, as a tag may have what a person typed.
- **Only with an event, and only in a window.** An `accordion_item` or a row of a list has an id because events bring it. A
  `Hob.View` stays as it is.

## Consequences

- An id of hob's changes when the template is edited. Tests name a control by its text or its tag.
- In a list, a tag that changes with the state still loses the focus. The guide says to give an id then.
- Moving a control into another function while developing makes it another one, once.

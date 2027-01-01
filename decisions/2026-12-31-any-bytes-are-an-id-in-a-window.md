# Any bytes are an ID in a window

- Date: 2026-12-31
- Status: accepted; built, for a `Hob.Window` (GenericJam/hob#93)
- Changes: `2026-12-31-a-shown-text-may-be-any-bytes.md`, which refuses them everywhere

## Context

On Linux a file's name can be any bytes. `drag_id={path}` and `value={path}` are what one writes in a file
manager. They worked in every test, and failed for the one person with a `caf\xE9.jpg` on an old disk.

## Decision

- **Such a name travels as a text a person can read**, `\x:caf\xE9.jpg` (`Hob.Element.Name`), and comes back as
  it was. So the inspector needs no second form of it. An ordinary name travels as it is.
- **Only what is a name is turned back.** hob writes the event of a `:change` when it builds the tree, and knows
  there whether the element brings a choice or what was typed. A mark in the text itself would change what
  somebody pastes.
- **Only in a `Hob.Window`.** In a `Hob.View` an event is the app's own string, which has no place for that.
  It raises as before.
- **The control of an extension raises too**, since hob can't know what its `:change` brings.
- The limits count the text that travels, so they say no by name sooner.

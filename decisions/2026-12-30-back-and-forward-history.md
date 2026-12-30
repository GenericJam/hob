# Back and forward history

- Date: 2026-12-30
- Status: accepted; built (`Hob.History`), not yet used by a window
- Source: GenericJam/gpui#150, "Decided" 11

## Context

mob's screens form a stack, as on a phone. Going back destroys the screen you leave, and the
screens below stay alive as processes, so going back finds them as they were.

Desktop programs such as browsers and file managers work differently. They keep a list of
places, and after going back you can go forward again.

## Decision

Back and forward are built into hob, **as an option**. A window, or each pane in it, can keep
a history of places (`Hob.History`).

| | mob's stack | hob's history |
|---|---|---|
| Going back | drops the screen you leave | keeps the way forward |
| Going somewhere new | adds to the stack | clears the way forward |
| An entry is | a kept process | plain data |

hob supplies the usual ways to use it, and disables them at either end:

- menu items;
- each system's own shortcuts;
- the mouse's back and forward buttons.

Turned down: mob's stack as it is, because it has no way forward.

## Consequences

- It is optional, so a window that doesn't move between places can ignore it.
- A place is data, so the window has to be able to show its contents from it. No process is
  kept with the state you left, unlike in mob.
- Two panes in one window can each have their own history.
- GPUI reports the mouse's back and forward buttons, but the Elixir side doesn't pass them on
  yet. That has to be added.
- It keeps history, so it gets property tests
  (`2026-12-30-property-tests-and-the-quality-gate.md`).

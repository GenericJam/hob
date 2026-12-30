# No remote displays

- Date: 2026-12-30
- Status: accepted
- Source: GenericJam/gpui#150, "Decided" 5 and step 5; GenericJam/gpui#147

## Context

The fork can show an app's windows on another machine, through `GPUI.Remote`. Its client
polls its display as the local runtime does, and remote sessions use `GPUI.Session`
directly.

The move to one process per window and pushed events (#147) changes both of those. #147
listed remote displays among the things that had to keep working, and asked whether they
should get per-window updates or full snapshots.

## Decision

**`GPUI.Remote` is not carried over to hob.**

- mob has no equivalent, and CaraScan doesn't use it.
- It isn't a way to develop for another system. The app still runs here, so its files, menus
  and dialogs are this machine's; only the picture is over there.
- Keeping it has a price: the remote client would have to move to the new event contract, and
  the question above would need an answer.

It does remove something that works today.

Turned down: porting `GPUI.Remote` along with the rest.

## Consequences

- An app and its windows run on the same machine.
- #147's requirement to keep remote sessions working, and its open question about what a
  remote display sends, no longer apply.
- Developing for another machine is a different thing and is still planned. `hob_dev` pushes
  changed modules to a small host program on each target, starts the app there, and reads
  logs, screenshots and the inspector back (roadmap step 5). The app runs on the target; its
  display isn't sent elsewhere.

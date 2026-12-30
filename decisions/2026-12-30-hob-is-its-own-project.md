# hob is its own project

- Date: 2026-12-30
- Status: accepted
- Source: GenericJam/gpui#150, "Decided" 1, 2 and 4, and steps 1 to 3

## Context

hob is the desktop sibling of mob: Elixir on the BEAM, drawn with GPUI. It starts from
Kevin's fork of GPUI for Elixir (`GenericJam/gpui`, from `elixir-crab/gpui`) and replaces
rext.

It could have stayed a fork. Two facts about Hex stand in the way of publishing one:

- the names `gpui` and `gpui_native` belong to upstream;
- a Hex package can't depend on a git fork.

## Decision

- A new repo that keeps the fork's full history.
- A full rename from `GPUI.*` to `Hob.*`.
- Upstream's copyright notice stays, and third-party notices are added.
- Later upstream fixes are ported by hand.
- The development tools are a separate, development-only package, `hob_dev`. An app must
  start and run without it.
- When in doubt, do what mob does.

Turned down: staying a fork under upstream's names, for the reasons above.

## Consequences

- After the rename, upstream's changes no longer merge as they are. Each fix we want is a
  piece of work, and someone has to notice it.
- The fork is frozen once its last issues (GenericJam/gpui#148 and #146) are done.
  CaraScan and CaraFile keep shipping from pinned commits of it.
- hob needs native binaries of its own.
- This step is done when CaraScan passes its tests on hob. Until the rename, the code here is
  still named `GPUI.*`.
- Code is copied from mob rather than extracted into a shared library, until after 0.1.
- Where hob differs from mob, the record for that decision says so.

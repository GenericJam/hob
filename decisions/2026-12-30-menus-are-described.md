# Menus are described, not set

- Date: 2026-12-30
- Status: accepted; the Elixir half is built (`Hob.Menu`), nothing draws these menus yet
- Source: GenericJam/gpui#150, "Decided" 7

## Context

The fork sets menus with a call, `set_menus/2`. A window's contents work differently: the
author describes them from the assigns in `render/1`. An item that should be disabled or
ticked depends on the same assigns, so with a call the app has to remember to set the menus
again whenever they change.

## Decision

- A window describes its menus in **`menus/1`, from the assigns**, as `render/1` does the
  contents. This replaces `set_menus/2`.
- Items can be disabled, ticked or nested.
- Choosing an item sends `{:click, tag, info}`, like a button
  (`2026-12-30-a-click-brings-the-keys-held.md`; this record first said `{:click, tag}`).
- hob adds the Mac app menu (About, Settings, Quit) and fills in the standard Edit and
  Window menus.
- The bar is **native on macOS** and **drawn by GPUI on Windows and Linux**, where it should
  also open with Alt.

Turned down: keeping `set_menus/2`.

## Consequences

- A menu item and a button with the same tag are handled by the same clause.
- The Mac menu bar is one of the services the OS does
  (`2026-12-30-gpui-draws-the-os-does-services.md`). On Windows and Linux hob has to draw the
  bar and handle its keys.
- Back and forward use menu items too, and disable them at either end
  (`2026-12-30-back-and-forward-history.md`).
- Right-click menus on an app's own content are needed as well. This record doesn't settle
  how; elixir-crab/gpui#13 is an open proposal upstream.

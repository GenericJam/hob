# A click always brings the keys held

- Date: 2026-12-30
- Status: accepted; built (`Hob.Native.GPUI`), for menu items in Elixir only
- Source: GenericJam/hob#18, decided by Kevin
- Settles: what `2026-12-30-native-input-arrives-in-handle-info.md` left open

## Context

Shift-click and Ctrl-click mean something in most desktop programs: select up to here, add this
one. mob's tap is `{:tap, tag}`, as a phone has no held keys. A click needs a place for them.

## Decision

A click is always `{:click, tag, info}`. `info` is a map and always there:

- `%{modifiers: []}` for a plain click, `%{modifiers: [:shift]}` with Shift held. The names are the
  ones the native side reports already: `:primary` (Command on a Mac, Ctrl elsewhere), `:ctrl`
  (only on a Mac), `:alt` and `:shift`.
- A menu item sends the same shape, chosen with the mouse, the keyboard or its shortcut.
- New facts about a click go into the map, not into a longer tuple.

`{:change, tag, value}` stays as it is.

Turned down: `{:click, tag}`, with a third element only when a key is held. A window that doesn't
expect it would miss that click, and nothing would tell.

## Consequences

- Most windows write `handle_info({:click, :save, _info}, socket)`.
- One clause handles a button and the menu item with the same tag.
- `{:click, :save}` without the info is an easy mistake, for people who come from mob too. The
  warning about an event that no clause handles shows the pattern to write.

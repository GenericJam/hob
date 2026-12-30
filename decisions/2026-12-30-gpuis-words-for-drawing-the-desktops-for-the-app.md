# GPUI's words for drawing, the desktop's words for the app

- Date: 2026-12-30
- Status: accepted
- Source: GenericJam/gpui#150, "Decided" 3, 8 and 10

## Context

The fork mixes words from two places. `<div>`, `<text>` and Tailwind-style classes are how
GPUI itself describes layout. `phx-click` comes from Phoenix. hob needs one rule for which
words an app author meets.

mob faced the same question one level up. It chose its own words for how an app is
organised: screens instead of pages, and a stack instead of routes.

## Decision

- **Drawing keeps GPUI's words.** Views keep `<div>`, `<text>` and Tailwind-style classes.
  hob wraps GPUI and doesn't hide it.
- **The app gets the desktop's words:** windows, panes, menus and shortcuts, not pages and
  routes. The unit an author writes is `Hob.Window`.
- **Phoenix's words go,** because they belong to neither. It is `on_click={:save}`, which is
  also GPUI's name, instead of `phx-click="save"`.
- **Classes take theme colour names,** the ones the component theme already has, instead of
  fixed colours.

Turned down:

- A translation layer with hob's own drawing words on top of GPUI's.
- `Hob.Screen`, after mob. On a desktop a screen is a monitor, and GPUI says window too.

## Consequences

- What is written about GPUI's layout also describes hob's.
- hob's drawing vocabulary is tied to GPUI's. That is on purpose, and it is the one
  exception to keeping GPUI behind `Hob.*` modules
  (`2026-12-30-gpui-draws-the-os-does-services.md`).
- Someone coming from mob finds the same shape with some different names, and someone
  coming from LiveView has to learn the event names.
- `on_click` and the other event names arrive with the mob-shaped core (roadmap step 4),
  where apps are ported once. Until then the code still says `phx-click`.

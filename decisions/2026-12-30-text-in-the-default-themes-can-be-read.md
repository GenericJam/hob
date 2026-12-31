# Text in the default themes can be read

- Date: 2026-12-30
- Status: accepted
- Source: #36, found with "Hob check" (#9)

## Context

gpui-component's default themes come from a design that prefers soft colours. Measured, the text of
the danger, warning, success and info buttons had a contrast of 1.5 to 2.9 to 1 in the light theme,
and table headings 2.5 in the dark one. WCAG 2.2 asks for 4.5 for text of that size (1.4.3). hob's own
`a11y_audit` reported every app that used such a button.

## Decision

- **The default themes keep to 4.5 to 1**, for every pair of text and background hob knows of,
  hovered and pressed too. A Rust test in `theme_colors.rs` measures them. A new pair goes in there.
- **The same Tailwind hues, in darker shades** in the light theme and lighter ones in the dark. The
  tinted look of the buttons stays. Only warning changes its hue in the light theme, from yellow to
  amber, because no yellow can be read on white.
- **The change is in the vendored theme file.** An app's own colours go over it as before.

Turned down:

- **Choosing black or white text by the background**, as the selected table row does. On a pale red
  button it gives black, and danger looks like any other button.
- **Leaving it to each app.** The first thing somebody sees of hob would fail hob's own audit.
- **Correcting an app's own colours.** They are the app's decision; `a11y_audit` tells it.

## Consequences

- hob looks a little different from other apps made with gpui-component.
- An update of gpui-component can bring its colours back. The test fails then.
- Disabled controls are left out, as WCAG does. So are borders and icons, for which it asks 3 to 1
  (1.4.11). Nobody has measured those.

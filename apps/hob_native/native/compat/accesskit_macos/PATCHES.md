# accesskit_macos (patched copy)

The published crate `accesskit_macos` 0.26.3 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0 here; upstream is MIT or Apache-2.0, and its package has no licence file,
so the text is added. Every change carries a `HOB PATCH:` comment; `diff -r` against the
published crate shows nothing else but this file and the licence.

## Patches

- **Whether something is open** (`src/node.rs`, `src/event.rs`): VoiceOver wasn't told whether an accordion
  section, a menu or a popover is open. Upstream doesn't tell it either (AccessKit/accesskit#904). Written so
  that it could be sent there as it is. Tested by `os_a11y_gallery_test.exs`.
- **The mark of a checked menu item** (`src/node.rs`): `AXMenuItemMarkChar` is "✓", as in AppKit's own menus and in
  browsers. VoiceOver says the mark and made nothing of the value 1. AccessKit/accesskit#928 proposes the same.

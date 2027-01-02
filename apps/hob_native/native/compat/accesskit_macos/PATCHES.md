# accesskit_macos (patched copy)

The published crate `accesskit_macos` 0.26.3 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0 here; upstream is MIT or Apache-2.0, and its package has no licence file,
so the text is added. Every change carries a `HOB PATCH:` comment; `diff -r` against the
published crate shows nothing else but this file and the licence.

## Patches

- **Whether something is open** (`src/node.rs`, `src/event.rs`): VoiceOver wasn't told whether an accordion
  section, a menu or a popover is open. Upstream doesn't tell it either (AccessKit/accesskit#904). Written so
  that it could be sent there as it is. Tested by `os_a11y_gallery_test.exs`.
- **Opened or closed with the keyboard** (`src/event.rs`, `to_look_at_again`): VoiceOver of macOS 27 is silent on
  `AXExpandedChanged`. Told of `AXLayoutChanged` with the element its cursor is on, it reads that again with the
  new state. For a button in a heading that is the heading. Tested by `os_a11y_macos_test.exs`.
- **Headings** (`src/node.rs`): the role is `AXHeading`, upstream has `Heading`, and its value is the level, as in
  WebKit.
- **The mark of a checked menu item** (`src/node.rs`): `AXMenuItemMarkChar` is "✓", as in AppKit's own menus and in
  browsers. VoiceOver says the mark and made nothing of the value 1. AccessKit/accesskit#928 proposes the same.

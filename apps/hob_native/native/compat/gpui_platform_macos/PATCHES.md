# gpui_platform_macos (patched copy)

The published crate `gpui_platform_macos` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **A disabled menu item is grey** (`src/platform.rs`, `mark_disabled`): upstream says `setEnabled:`, but
  a menu that enables its items itself, as every menu does unless told otherwise, asks
  `validateMenuItem:` each time and forgets it. `macos-agent.yml` looks at it on a Mac.

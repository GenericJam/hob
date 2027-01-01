# gpui_platform_macos (patched copy)

The published crate `gpui_platform_macos` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **`path_dialog`** (`src/platform.rs`; `for_sheet` in `src/window.rs`): the dialogs for files, as the
  patch to `gpui` describes them, as a sheet on the window that asks. If that is hidden, minimized or
  has a sheet already, the panel stands alone, as upstream's always does. A panel offers all types
  together and shows no labels. **Not tried on a Mac:** it was type-checked on Linux.
- **A disabled menu item is grey** (`src/platform.rs`, `mark_disabled`): upstream says `setEnabled:`, but
  a menu that enables its items itself, as every menu does unless told otherwise, asks
  `validateMenuItem:` each time and forgets it. `macos-agent.yml` looks at it on a Mac.

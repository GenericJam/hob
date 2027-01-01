# gpui_platform_windows (patched copy)

The published crate `gpui_platform_windows` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **`path_dialog`** (`src/platform.rs`): the dialogs for files, as the patch to `gpui` describes them.
  Upstream's owner is the window that is active just then; here it is the one that asks. **Not tried
  on Windows:** it was type-checked on Linux.

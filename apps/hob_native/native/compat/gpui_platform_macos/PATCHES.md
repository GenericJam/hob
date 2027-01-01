# gpui_platform_macos (patched copy)

The published crate `gpui_platform_macos` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patches

- **`path_dialog`** (`src/platform.rs`; `for_sheet` in `src/window.rs`): the dialogs for files, as the
  patch to `gpui` describes them, as a sheet on the window that asks. If that is hidden, minimized or
  has a sheet already, the panel stands alone, as upstream's always does. A panel offers all types
  together and shows no labels. `macos-agent.yml` tries it on a Mac.
- **`open_external`** (`src/platform.rs`): as the patch to `gpui` describes it, by `NSWorkspace`. Upstream
  runs the command `open` for a file. `macos-agent.yml` tries it on a Mac.
- **A save panel's name is handed on as it is** (`src/platform.rs`, `prompt_for_new_path`): upstream cuts
  `report.10.1` to `report.10`, because an early macOS 15 could make `a.sql.s` of `a.sql`. The system
  never asked about replacing `report.10`, so another file could be lost. 15.8.3 makes no such names.
- **A disabled menu item is grey** (`src/platform.rs`, `mark_disabled`): upstream says `setEnabled:`, but
  a menu that enables its items itself, as every menu does unless told otherwise, asks
  `validateMenuItem:` each time and forgets it. `macos-agent.yml` looks at it on a Mac.

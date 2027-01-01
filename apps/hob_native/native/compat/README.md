# Patched copies of upstream crates

Each directory is a crate from crates.io, at the version `Cargo.lock` pins, with a few
changes. The workspace `Cargo.toml`, and `hob_nif`'s `.cargo/config.toml` for builds of the
Hex package, substitute them through `[patch.crates-io]`, so every crate that names one
(gpui_platform, gpui-component, our own) builds against these copies. `cargo tree -i gpui`
shows `gpui` coming from `compat/gpui`, and in `Cargo.lock` the patched packages have no
`source` line.

| Directory | Upstream | Why |
| --- | --- | --- |
| `accesskit_atspi_common` | `accesskit_atspi_common` 0.19.1 | on Linux, whatever is disabled says so to screen readers |
| `accesskit_macos` | `accesskit_macos` 0.26.3 | VoiceOver is told whether a section, a menu or a popover is open |
| `gpui` | `gpui` 0.3.0 | animation clock, input and accessibility hooks for the inspector, rounded clips, drawing and focus fixes |
| `gpui-base` | `gpui-base` 1.2.0 | caret, transitions and scrollbars follow the clock; a disabled text field says so |
| `gpui-component` | `gpui-component` 1.2.0 | what the inspector needs of dialogs, menus and sidebars, and the clock |
| `gpui_platform_linux` | `gpui_platform_linux` 0.3.0 | window capture, display scale simulation, X11 focus and key repeat, drawing obscured X11 windows |
| `gpui_platform_macos` | `gpui_platform_macos` 0.3.0 | dialogs for files belong to the window that asks; a disabled menu item is grey |
| `gpui_platform_windows` | `gpui_platform_windows` 0.3.0 | dialogs for files belong to the window that asks |
| `gpui_renderer_wgpu` | `gpui_renderer_wgpu` 0.3.0 | window capture on Linux |

Every changed file says so in `HOB PATCH` comments, at each change (Apache-2.0 asks for it).
Each directory's `PATCHES.md` lists them.

Commit `4b992e9e` has the crates byte for byte as published (`accesskit_atspi_common`: `bc5f24be`,
`accesskit_macos`: `a0ac0e94`), so

```sh
git diff 4b992e9e -- apps/hob_native/native/compat/gpui/src
```

is our patch of one. `.cargo_vcs_info.json` names the upstream commit. The Hex package leaves
out what only a crate's own development needs (`examples`, `benches`, `tests`, `docs`,
`test_fonts`, `Cargo.lock`, `Cargo.toml.orig`): half its size.

The copies are not workspace members, so `mix ci` neither formats nor tests them. What our
patches do is tested in `hob_nif` and the E2E tests; the tests kept with a crate
(`tests/hob.rs`, `tests/animation_clock.rs`, `src/hob_patch_tests.rs`) are run by hand after
changing it, as its `PATCHES.md` says.

## Moving to a new version

1. Save the current changes: `git diff <commit as published> --
   compat/<crate> > crate.patch`, for each crate.
2. Set the new exact versions in the three `apps/*/native/Cargo.toml`. gpui-component names
   one exact gpui: they move together. Compare `rust-toolchain.toml` with gpui's.
3. Replace each directory with the published crate
   (`https://static.crates.io/crates/<name>/<name>-<version>.crate`), nothing changed, and
   commit that alone; put its hash in this file.
4. Apply `crate.patch` and resolve rejects by hand: every hunk
   is a `HOB PATCH` site. Then look for animation timing upstream added (`Instant::now`,
   `executor().now()`, `timer(`, `request_animation_frame`) and route it through
   `gpui::animation_clock` the same way.
5. `cargo metadata --format-version 1` updates `Cargo.lock`. Check `cargo tree -i gpui
   --locked` (one gpui), `mix rust.clippy`, `mix hob.test.native`, `mix hob.test.e2e` and
   `mix hob.test.packages` (the Hex package carries this directory and `Cargo.lock`).
6. Run `mix hob.notices`.

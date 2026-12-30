# What keeps the name GPUI

- Date: 2026-12-30
- Status: accepted
- Source: GenericJam/gpui#150, step 2; `dev/rename_to_hob/rules.exs`

## Context

"GPUI" had two meanings in the fork: the Elixir library, which is hob now, and Zed's Rust
toolkit, which still draws it. The rename touched some 9,000 places in 800 files while other
branches were landing.

## Decision

A program renames, `dev/rename_to_hob.exs`, so it can run again on a newer main. Each "gpui"
needs a rule that says which meaning it has; one without a rule stops the program.

These keep the name:

- the toolkit's crates, types and environment variables, and prose about what the toolkit does;
- functions of our Rust code that act on the toolkit (`run_gpui`, `open_gpui_window`), and
  `gpui` where a generator means the crate (`[:gpui, :FontWeight, :BOLD]`);
- the family name in the test font `digits.ttf`, and the code that asks for it: the name is
  inside a binary file, where the program looks but doesn't write;
- the host name `:gpui_component`, because it names the crate `gpui-component`;
- history: released changelog entries, `decisions/`, `notes/`, links to the fork's issues,
  credits and copyright notices;
- the vendored crates in `apps/hob_native/native/compat`. Only our patch notes in them say hob
  (`HOB PATCH`).

There are no aliases for the old names. The fork's checksum manifest and source digest are
deleted: they describe the fork's release files. Until hob has a release, the native library is
built from source.

Turned down: keeping `GPUI_HEADLESS` for our headless windows. The official
`gpui_platform_linux` 0.3.0 reads that variable for its own headless platform, which has no
real windows, so ours is `HOB_HEADLESS`.

## Consequences

- An app moving from the fork changes its module names, configuration and environment
  variables in one go: `docs/porting-from-gpui.md`.
- `Cargo.lock` is renamed as text. Zed's revision is pinned only there, and Cargo would resolve
  it again for a crate name it doesn't find.
- The program and its rules stay until every branch made before the rename has landed or been
  dropped. Then they are deleted, in one commit of their own.

# hob: instructions for people and agents

You're in **hob**, the library a hob desktop app is built on. Read this before changing
anything. The first half is how we work, brought over from
[mob](https://github.com/GenericJam/mob); the second is how to build, test and drive the code
that is here today.

**The state of things:** this is the GPUI fork's code with its full history, renamed to hob.
The plan is [the roadmap](https://github.com/GenericJam/hob/issues/1);
the reasons are in [`decisions/`](decisions/README.md).

## The three repositories

| Repository | What lives there | Edit it when |
| --- | --- | --- |
| **hob** | The runtime library: windows, drawing, input, components, the native code | An app behaves differently at run time |
| **hob_dev** | Development only: Mix tasks, the MCP server and dashboard, smoke flows, pushing code to other machines | The change helps someone build an app, and the app never needs it |
| **hob_new** | The project generator, an archive with no Hex dependencies | New projects should start out differently |

A change people notice often touches all three. An app must start and run without hob_dev.

## What to decide by

- **When in doubt, do what mob does,** and say so in the change. Note any deliberate difference
  in a decision record.
- **GPUI's words for drawing, the desktop's words for the app.** `<div>`, classes and `on_click`
  stay as they are; an app is organised in windows, panes, menus and shortcuts.
- **Look in `decisions/` first.** Don't reopen a settled question without new facts.
- **Plain Elixir over cleverness.** Three similar lines beat a helper nobody needed. Don't add
  what wasn't asked for.

## Tests are part of the change

New behaviour comes with a test. The bar isn't coverage, it is: **would this test fail if the
change were reverted?** Check by reverting it. A test that passes either way is worse than none,
because it is claimed as evidence.

- Tests wait for events, not for time to pass.
- Verify effects, not exit codes. A tool that succeeded proves only that it ran.
- When a number is better than theory allows, the measurement is wrong. Find out why first.
- Say how far you checked: static checks, unit tests, a headless window, a real window, each
  system, a released build. An unavailable step is a fine answer; a silently skipped one isn't.

### Property tests

Anything that parses, validates, encodes, orders or keeps history has at least one property
(`use ExUnitProperties`, from `stream_data`), beside its ordinary tests.

- Name the invariant: `property "going back and then forward returns to the same place"`.
- Good ones here: any binary gives an answer and never raises; decoding what was encoded gives it
  back; an operation and its opposite cancel out; the result doesn't depend on the order given.
- Generators for shapes used in more than one file go in `test/support/`.
- When a property finds a bug, keep the shrunk case as an ordinary test as well.
- They run 100 times each. Before you trust a new one, run it 1,000 times:
  `ELIXIR_ERL_OPTIONS="-stream_data max_runs 1000" mix test FILE`. Rare cases turn up there.
- Don't restate the implementation as a property. If you can't name an invariant, write examples.

## Before you commit

1. `mix ci`. It takes a while; nothing shorter counts before a push. The formatter, Credo, ExDNA
   and Reach each name their files in their own configuration (`.formatter.exs`, `.credo.exs`,
   `.ex_dna.exs`, `.reach.exs`) and pass on nothing at all: add a new directory of Elixir code to
   all four, and look at the number of files they report. The lists at the top of `.credo.exs`
   are old findings; take files off, don't add any.
2. For a change with behaviour, **a review by a separate agent**, not a second read of your own.
   Give it the diff and its base, what the change claims, and what you are least sure of. Ask for
   `file:line`, ranked as blocking, should-fix or nitpick, with what it checked in the source kept
   apart from what it is reasoning about. Skip it only for mechanical changes.
3. **The decision log, both ways.** Does this need a record? Does it make an existing one untrue?

Before merging, a second review of the pull request: is it finished, and does it still fit a
`main` that has moved? CI must be green and newer than the last commit.

`mix setup` installs the pre-push hook, which checks formatting, Credo and warnings.

## The decision log

Anything a reader in six months would ask "why?" about goes in `decisions/YYYY-MM-DD-slug.md`,
one decision to a file, in the same commit as the change. Add files; don't rewrite them. When a
decision changes, write a new one and mark the old one superseded. Record it especially when it
goes against what an agent would do by default, or every new session will argue it again.

## Don't write this

`mix credo --strict` refuses most of it (`ex_slop` and `jump_credo_checks`); not writing it
saves a round trip.

- **Errors:** no blanket `rescue _ -> nil`, no rescuing only to log, no `try` around functions
  that don't raise. Let it crash, or return a tagged error the caller can match.
- **Docs and comments:** no "This module provides…", no comments that repeat the code, no
  `# Step 1`. A comment says why.
- **Maps:** one kind of key per map, normalised where the data comes in.
- **Enum:** use the function that exists (`Enum.reject/2`, `Map.new/2`, `Enum.map_join/3`,
  `Enum.sort(list, :desc)`).
- **Validation:** at the edges (user input, files, native code, plugins), not between our own
  functions.
- **Database:** filter in the query, not in Elixir; no query inside a loop.
- **Atoms:** never made from input.

## Agents are users too

Most hob apps will be written with an agent, and agents drive the running ones. When you add a
feature, add the way to read its state as text. If the only way to check something is to look at a
picture, propose the smallest readback that would make that unnecessary.

## Keep this file current

When you change something it describes, change it in the same commit. If something bit you that
should have been here, add it.

---

# The code as it is today

These rules came with the fork.

### Development

```sh
mix deps.get
mix ci
```

### Conventions

- Use `mix ci` for the full development validation suite before finishing changes.
- Before pushing to `main` (or a PR), run locally what CI runs, so CI only confirms:
  - macOS: `mix ci`, `mix hob.test.native`, `mix hob.test.e2e`, and
    `mix hob.test.packages` when packaging changed.
  - Linux, in a container with the CI packages (Xvfb, Lavapipe, `inotify-tools`):
    `MIX_ENV=test mix ci`, `mix hob.test.mode_switch` and `mix hob.test.e2e`. GitHub runs
    the last for every pull request that touches code (`window-tests.yml`, about 20 minutes);
    when it fails, the run has the log and a video of the screen, both with the time. Linux CI
    is x86_64; an aarch64 container also catches lints that differ by `c_char` signedness.
  - Windows can't be checked from macOS or Linux here: Windows CI on the push is the check.
- Run `mix hob.test.packages` for package-boundary changes. Before publishing,
  run `mix ci` and `mix hob.release.check`; the release check includes clean
  package consumers, documentation, dependency audits, and license checks.
- For Phoenix/web apps, keep Phoenix's generated guidance, but treat this VibeKit section as the final quality gate.
- For non-web Elixir projects, VibeKit is the default project baseline.
- Keep changes small, tested, and formatted.
- After changing `Cargo.lock`, a native `Cargo.toml`, a vendored crate or an Elixir package hob
  needs at run time, run `mix hob.notices`; it makes the licence notices apps ship
  (`apps/hob/guides/deployment/native-builds.md`, "Third-party notices").
- **When you change a control's attributes** or the first sentence of its documentation, run `mix hob.controls`;
  it makes the guide "All controls".
- Design reference: the owner also maintains mob (`mob`, `mob_dev`). For design and
  type-system choices (conventions, asset locations, Mix task shape and flags, options,
  structs, output), follow what mob does and say so in the change, noting any
  deliberate difference. Example: `priv/branding/icon.png` and `mix hob.icon --source`
  mirror mob's `icon_source.png` and `mix mob.icon --source`; `mix hob.doctor` follows
  `mix mob.doctor`.

### Test structure

- Put focused unit tests in `test/hob/` and cross-process or transport tests in
  `test/integration/`.
- Put real platform-window and operating-system interaction tests in `test/e2e/`.
  Keep environment orchestration in Mix tasks and reusable drivers in
  `test/support/`; examples are documentation, not test runners.
- Run native E2E coverage as ordinary ExUnit under Xvfb/Lavapipe:
  `MIX_ENV=e2e xvfb-run -a dbus-run-session -- mix test --only e2e test/e2e`.
  It must not require a desktop environment or window manager.
- Assert behavior and generated output. Do not enforce architecture with source
  greps or policy-shaped ExUnit tests; use Reach, Credo, ExDNA, or schema-driven
  behavioral coverage.

### Test synchronization and presentation

- Keep public consumer helpers under `Hob.Test`; repository-only fixtures and
  desktop drivers belong under `Hob.TestSupport`. Do not add `HobTest` modules.

- Test a `Hob.Window` with `open_window!/3` of `Hob.Test`, without a screen, or drawn with
  `open_window!(ui, ...)` under `native: ...` (`apps/hob/guides/testing/application-tests.md`).
  `Hob.TestSupport.FakeNative` is for the window core itself.
- Use the existing `Hob.Test, native: ...` harness for control events, layout,
  reconciliation, focus, keyboard behavior, and deterministic animation timing. Assert
  roles, names, states and focus with `accessible/2` / `aria_snapshot/2` (the real
  AccessKit tree).
  Extend its generic commands rather than introducing a parallel test framework.
- Reserve desktop E2E for OS input delivery, native window lifecycle/chrome,
  platform integration, and representative visual captures.
- Import test actions and alias domain modules/structs. Assert native events with
  ordinary ExUnit `assert_receive`; use committed update snapshots when testing
  runtime subscriptions. Subscribe before actions and correlate the source.
- Perform actions once, outside wait/retry loops. Prefer completion messages to
  sleeps or repeated snapshot assertions. Use `advance/2` for native animation
  time. Driver input pacing and bounded OS discovery are distinct from waiting
  for application state.
- Keep visual fixtures readable: visible labels/values, explicit themes, matching
  surfaces, distinguishable selected/disabled/focus states, and adequate spacing.
  Name intentional clipping or low-contrast regression fixtures explicitly.

### Driving a running app

- To check a UI change in a real window, drive it with the inspector, not by asking a
  person: run `mix hob.server` (MCP endpoint; `apps/hob_dev/README.md`) or start the
  app with `HOB_INSPECT=1` and use `mix hob.inspect` (`apps/hob/guides/testing/inspector.md`).
- The inspector takes an app of `Hob.Window`s as it takes any other: in Elixir its
  `Hob.Windows`, by name or process. `--window` and `window` take a window's name too, as
  `windows` lists it. A test of such a window on a real screen goes in
  `apps/hob_native/test/e2e/hob/windows/`, with `Hob.TestSupport.Desktop.WindowCase`, and
  runs with `mix hob.test.e2e`.
- In an app's own repository (Hob as a dependency): give its `mix.exs` the
  `hob.inspect` alias from the inspector guide ("From a terminal"), or each
  `mix hob.inspect` after a change to a Hob path dependency first rebuilds Hob and its
  NIF (minutes; the build's output on stdout breaks `| jq` and `| head`). `hob.smoke`,
  `hob.monkey`, `hob.record` and `hob.server` come from `hob_dev`: add
  `{:hob_dev, path: "../hob/apps/hob_dev", only: :dev, runtime: false}` to run them
  in the app's directory, else run them from the Hob checkout (`mix hob.smoke
  APP/smoke --cwd APP`, `mix hob.monkey APP`).
- Run apps headless unless the user wants to watch: `launch` with `headless: true`,
  `mix hob.smoke --headless`, or `HOB_HEADLESS=1` (or `config :hob, headless: true`)
  keeps the app's windows off the screen while you drive it. They are real windows that
  are never shown or activated and never get the system's mouse or keyboard (no Dock
  icon on macOS); every inspector command, screenshots included, works as with visible
  ones. URLs and files the app opens or reveals with the system open nothing: `opened`
  lists them (`--clear` forgets them), and notifications aren't posted. `activate` makes
  a window the app's active one without bringing it forward, unanswered file dialogs
  read as cancelled, and the clipboard is the process's own. macOS, Linux X11/Wayland
  and Windows; `capabilities` says `headless: true`.
- The loop: `aria_snapshot` to see the window (lines carry `#id`s usable as targets),
  act with a selector (`{"role": "button", "name": "Save"}`), `expect` the outcome,
  `screenshot` when a picture helps. Actions auto-wait for their target (present,
  visible, unmoved across frames, enabled, not covered); never sleep before them.
- An action's `effect.verdict` of `no effect: nothing handled` is a finding, not
  noise: wrong target, disabled control or missing handler.
- Animations and the blinking caret make captures differ: `clock finish` (finite
  animations at their end, spinners at their start, caret hidden) before a screenshot
  you compare, `clock pause` / `clock advance MS` to look at an animation frame by frame
  (one that starts while paused starts at the paused time), `clock resume` when done.
  The clock is the app's, for every window.
- Check bigger text, dark mode and copy/paste with the inspector, not the computer's
  settings: `text_scale 1.5` acts as the user raising the system text size (an app with
  `ui_scale: :system` lays out again and hears `{:ui_scale, 1.5}`; any other app ignores
  it, and the result's `note` says so; `text_scale system`
  ends it), `ui_scale N` sets the app's own scale, `appearance dark|light` makes the
  windows report that appearance as a system switch would (`appearance system` ends
  it), `clipboard set TEXT` before the app pastes and `clipboard` after it copies.
  Text size and appearance are the app's, for every window.
- Queue `file_chooser` answers before the action that opens a file dialog; with none
  queued the OS dialog opens and only a person can close it. An answer no dialog used
  stays queued for the next one: `file_chooser {"clear": true}` drops them. `menu`
  chooses menu items.
- Test dropping files onto the app with `drop_files {"target": ..., "paths": [...]}`,
  not by asking a person to drag them from the file manager: the window gets the drag
  the OS would deliver (enter with the paths, moves, drop; `cancel: true` leaves
  instead). The paths must exist. Its `outcome` names the drop target that took them,
  or why none did.
- Test text an input method composes (Japanese, Chinese or Korean input, accents typed
  with dead keys) with `compose`, not a system IME: `compose {"target": ..., "text":
  "にほん"}` shows it marked, `"commit": true` (with the candidate's `text`, or without
  to keep the marked text) ends it, `"cancel": true` removes it, `"dead_keys": true`
  types `"´e"` as é. Marked text is in the field's `value`; `phx-change` comes only with
  the commit, as in a browser.
- Zoom and pan a `UI.pan_zoom` (a scanned page, an image) as a trackpad does: `pinch
  {"target": ..., "factor": 2}` (aim at `[x, y]` to zoom around it), `scroll` to pan,
  `scroll` with `"modifiers": ["primary"]` for Ctrl/Cmd + wheel, `dblclick` to toggle
  fitted/actual size. `find` reports its view as `pan_zoom` and its zoom as `value`.
- Drive gestures as the platform delivers them, not by asking a person: `swipe
  {"target": ..., "direction": "up"}` (two fingers on a trackpad; the content follows
  them), `long_press {"target": ..., "duration": 800}` (press, hold, release) and `touch
  {"target": ...}` (a finger tap, a click; with `"by": [0, -200]` a pan). GPUI has no
  rotate event, and `long_press` is the mouse's: GPUI's touch long press isn't driven
  yet. Say so rather than faking one.
- Test window states with the inspector: `minimize` / `restore`, `maximize` /
  `unmaximize`, `fullscreen` (`{"exit": true}` leaves), `move_window {"x", "y"}` or
  `{"display": ID}` (ids from `displays`); each waits for the window system and returns
  the state `windows` also reports (`minimized`, `maximized`, `fullscreen`, `display`),
  and views hear `handle_window_event(:state, ...)`. `display_scale 2` acts as moving the
  windows to a 200 % display (the OS setting is never touched; `display_scale system`
  ends it). Headless windows simulate the states; on Linux X11 they need a window manager,
  and Wayland can't report minimized or move windows.
- Scroll a `<scroll>` with `scroll {"target": ..., "dy": 300}`: it fails if the area
  could move that way and didn't, and its `scrolled` gives the new `offset` and `max`. `find`
  reports a scroll area's `scroll` (`offset`, `max`, the scrollbar `thumb` to `drag`);
  `scroll_to` brings an element into view.
- Hover, press and focus styles (`hover:`, `active:`, `focus-visible:`, `group-hover:`
  ...) are native; check them with `hover` / Tab / `down` (held until `up`), then `expect
  {"interaction": "hover"}` (or `active`, `focus-visible`, a list) and `find`'s
  `states` and `visible` (a `group-hover:visible` child reads `visible: false` until
  its group is hovered), plus a screenshot when the colour itself matters.
- Use `eval` to put test data in place through the app's own functions (`--timeout MS`
  stops code that hasn't returned by then). Point apps at scratch data and export folders
  through `launch`'s `env`: inputs change real data.
- Fake an app's outside dependencies (device links, HTTP APIs, helper ports) with
  `Hob.Stub` (`apps/hob/guides/testing/stubs.md`) instead of ad-hoc `eval`: `stub
  {"name": ..., "with": ...}` activates a registered fake, `stub {"name": ..., "emit":
  ..., "args": ...}` sends events into its sink, `stubs` reads status and calls (each
  action's `effect.stub_calls` shows calls made during it), `expect {"stub": {"name",
  "called", "times"}}` asserts calls, and `HOB_STUBS` in `launch`'s `env` activates
  fakes from boot. `stub` steps replay in flows, and `Flow.run` resets all stubs before
  and after each flow. For Req HTTP clients, use `Hob.Stub.Req` (optional `:req` dep).
- For "is it slow / does it leak": `perf {"mark": "warm"}` after warming the app up,
  act, then `perf {"since": "warm"}` (each window's frames with avg/p95/max build-and-paint
  ms and slow frames; BEAM and resident memory growth). Pin it in a smoke flow with
  `expect {"perf": {"since": "warm", "max_frame_ms": ..., "memory_growth_mb": ...}}`.
  Trace steps record the same per step.
- When a launched app dies, read `output`: its `crash` gives the exit status or signal,
  the native panic or fatal signal with thread and backtrace, the crash report file, the
  OS crash report (macOS) or `coredumpctl` hint (Linux), and the last step of a trace it
  was recording. `trace_start {"video": true}` adds `video.png` (the window, as an
  animated PNG) to a trace when the steps' screenshots aren't enough to see what happened.
- Record a trace while exploring or reproducing a bug: `trace_start`, drive the app,
  `trace_stop`. Its `index.html` shows every step with before/after screenshots and
  errors; its `flow.json` replays the actions and expects that succeeded (an `eval` that
  put test data in place only with `trace_start {"keep_eval": true}`; `trace_stop`'s
  `notes` say what was left out and which targets use ids that look generated). Save a flow
  that covers a fix or feature under the app's `smoke/` as a regression test, run it
  with `run_flow`, and run them all with `mix hob.smoke` (launches the app, replays
  every flow, fails naming the failing step or a health problem; `--headless`,
  `--junit`; `--jobs N` runs them on N headless instances, each with its own data
  directories; a step still running after `--step-timeout`, default 60 s, fails its
  flow). Failed flows keep their trace under `_build/hob_smoke/<flow>-<hash>/`.
- When a person shows how to reproduce something, have them record it instead of
  describing it: `mix hob.record --out smoke/<name>.json` (visible window; or
  `record_start` / `record_stop` on a running app) writes their clicks and typing as a
  flow with `#id` targets; add the `expect` steps and keep it.
- To see what testing never touched, read the coverage summary `mix hob.smoke` and
  `mix hob.monkey` print (and their `coverage.json`), or `coverage start` / `coverage`
  while exploring: handlers never reached, elements never acted on, views never rendered.
- After a UI change, `mix hob.monkey APP_DIR --duration 2m` throws random input at the
  app headless and stops at the first logged error, crash, dead process or hung
  command, printing the seed and failing step and writing a trace and a `flow.json`
  that replays it (`mix hob.smoke <flow> --headless`). `--exclude` destructive buttons;
  `--setup FLOW.json` replays a flow first on each instance (`eval` steps that put test
  data in place), so it explores populated screens rather than empty ones.
- Add a screenshot expectation (`expect {"screenshot": "<name>"}`, optionally with a
  `target`) to a smoke flow when a change is about how something looks (layout,
  styling, theme, a visual bug), not for state a text or value `expect` already pins.
  Mask what varies between runs (`"mask": [...]`); animations are finished and the
  caret hidden by default. Baselines are per platform,
  `test/screenshots/<name>-<darwin|linux|windows>.png` in the app (`@2x` before `.png`
  for a 2× display), committed with the
  change: the first run writes a missing one and fails, so look at it and run again.
  After an intended visual change rerun with `mix hob.smoke --update-screenshots` (or
  `update: true`), look at the rewritten images and commit them; a mismatch's
  expected/actual/diff images are in the failed flow's trace. Only the current
  platform's baseline can be made locally; leave the others to that platform's run.
- `reload` recompiles and loads Elixir changes, the app's and its path dependencies'
  (Hob itself). After a native (Rust) change it compiles nothing and answers
  `restart_required: true`: `restart` the app.
- Run `a11y_audit` after a UI change and fix what it finds (each finding names its rule,
  the element and the fix); add `expect {"a11y": {"max": 0}}` to the app's smoke flow so
  new findings fail it. For keyboard behaviour check `tab_order` (or `expect tab_order`);
  for what a screen reader announces, `announcements --clear`, act, then `expect
  announced`. These read the accessibility model screen readers get, not a screen reader:
  phrasing, reading order and screen reader navigation still need a person with
  VoiceOver, NVDA or Orca.
- Window capture (`screenshot`, the dashboard's live view) exists only in development
  builds of the NIF: `Hob.Native.NIF` adds the `inspect` cargo feature (gpui's
  test-support) for any `MIX_ENV` except `prod`/`release`, into a separate
  `priv/native/*-inspect` library.

### Local environment

- `rust-toolchain.toml` pins the toolchain CI uses. A `RUSTUP_TOOLCHAIN` set in the
  shell overrides it, and a newer clippy can report lints CI won't; keep both clean.
- The macOS desktop E2E suite (`mix hob.test.e2e`) drives the real mouse and keyboard:
  the app hosting the shell needs Accessibility and Screen Recording permission
  (System Settings › Privacy & Security). The suite says which one is missing. Where a
  person works on the Mac, wait until it is idle, and with a second display run it there:
  `HOB_DISPLAY=2 mix hob.test.e2e`. A few faults show only with two displays.
- The Linux desktop suite runs under Xvfb with Lavapipe (see Test structure); a
  container with the CI packages works on macOS hosts. Its dev-reload tests need
  `inotify-tools`.
- `mix hob.doctor` checks the Rust and platform build tools, line endings, the NIF
  built in `_build` and an app's identity and icon, printing a fix for each problem.
  Run it first when a build or an app fails.

### Windows

- From Git Bash, run Mix as `mix.bat`: plain `mix` runs the Unix script and fails with
  `syntax error: unexpected end of file`. mise is optional; with it, `mise exec --
  mix.bat …`.
- Quote `#ids` in shell arguments (`'#save'`): an unquoted `#` starts a comment.
- `.gitattributes` keeps files LF in the working tree. A checkout made with
  `core.autocrlf=true` before it existed keeps CRLF files, which `mix format
  --check-formatted` and `mix rustq.check` report as changed. Check the files out
  again once, after committing or stashing changes:
  `git rm --cached -r . -q && git reset --hard`.
- Building the NIF needs Rust's MSVC toolchain and Visual Studio 2022 Build Tools with
  the "Desktop development with C++" workload (`apps/hob/guides/deployment/native-builds.md`).
  `mix hob.doctor` says what's missing.

### Precompiled release invariants

- hob has no release yet. Releases are tagged `v<version>`, the coordinated version in
  every `mix.exs`; `Hob.Native.NIF` downloads them from GenericJam/hob releases. Steps:
  `apps/hob/guides/deployment/native-builds.md`, "Publishing a release".
- A release tag is immutable. Never delete, recreate, move, or force-push a
  release tag.
- The tag points to the validated release source commit before generated
  RustlerPrecompiled checksums are committed.
- The tagged workflow builds and publishes every variant: `vanilla`,
  `gpui-component` and their `-inspect` development builds.
- Generate `checksum-Elixir.Hob.Native.NIF.exs` only after the tagged archives
  have been published successfully.
- Once the tag run's checksum job has succeeded, commit the checksum manifest and
  `native-sources.sha256` (both release assets) as a follow-up commit on `main` and
  push it. Do not retag that commit; it does not need a release tag (consumers pinned to
  the tag build from source). Precompiled NIFs load only while the native sources match
  that digest.
- Generate the manifest with the official
  `mix rustler_precompiled.download Hob.Native.NIF --all --print` flow. If that
  command fails, stop and fix the package compilation or metadata path; do not
  introduce an ad hoc checksum format or generator.
- Run precompiled consumer validation on a runner matching the published target.
  The current archives target x86-64 Linux GNU, so macOS cannot prove the
  no-Cargo loading path and may legitimately select source fallback.
- Publish `hob_native` from the checksum-bearing follow-up commit while keeping
  the same package version as the immutable tagged artifacts.
- If tagged artifacts, checksums, or release metadata are wrong, abandon that
  release version and prepare the next release candidate or patch version.
  Never repair a published release by moving its tag.
- Before publishing `hob_native`, run both no-Cargo consumer checks on Linux:
  `mix hob.test.precompiled --host vanilla` and
  `mix hob.test.precompiled --host gpui_component`.
- Publish coordinated Hex packages in dependency order: `hob`, then
  `hob_components`, then `hob_native`, then `hob_dev`.
- `mix hex.build`/`mix hex.publish` in `apps/hob_native` copy the workspace
  `Cargo.lock` into `native/` first (it is git-ignored there), so a source build uses
  the versions hob is tested with. The gpui crates are also pinned exactly in the
  manifests; `apps/hob_native/native/compat/README.md` says how to move them.

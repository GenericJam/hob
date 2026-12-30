# Porting an app from the GPUI fork

hob is the fork `GenericJam/gpui` (branch `carascan`) under a new name, with fixes the fork doesn't
have. There are no aliases for the old names, so an app moves in one go. "GPUI" now means only Zed's
Rust toolkit, which still does the drawing.

**Read the Unreleased parts of `CHANGELOG.md` and `apps/hob/CHANGELOG.md` too,** also when your app
is on the fork's last commit. Some of the fixes refuse what the fork accepted: a raster size that
isn't a positive integer, a shortcut ending in a line break, a window title that isn't UTF-8, lengths
too large for the display. Such an error after the move comes from there, not from a name you missed.

The table was made from the source of CaraScan, an app on the fork. Nobody has ported an app with
it yet.

## What changes

| Old | New | Notes |
| --- | --- | --- |
| **Dependencies** | | |
| `https://github.com/GenericJam/gpui.git`, branch `carascan` | `https://github.com/GenericJam/hob.git`, branch `main` | hob isn't on Hex |
| `:gpui`, `:gpui_components`, `:gpui_native`, `:gpui_dev` | `:hob`, `:hob_components`, `:hob_native`, `:hob_dev` | `subdir: "apps/hob"` and so on; keep `override: true` |
| checkout `../gpui` | `../hob` | also in CI checkouts and cache paths |
| **Configuration** | | |
| `config :gpui, ...` | `config :hob, ...` | `inspect`, `headless`, `stubs`, `strict_keys`, `unknown_classes` |
| `config :gpui_native, build_native: ...` | `config :hob_native, build_native: ...` | |
| `config :gpui_native, GPUI.Native, host: :gpui_component` | `config :hob_native, Hob.Native, host: :gpui_component` | the host keeps its name: it is the crate `gpui-component` |
| `config :rustler_precompiled, :force_build, gpui_native: true` | `..., hob_native: true` | |
| **Code** | | |
| `GPUI.Something` | `Hob.Something` | every module |
| `~GPUI"""` | `~HOB"""` | |
| `import GPUI.Template, only: [sigil_GPUI: 2]` | `import Hob.Template, only: [sigil_HOB: 2]` | |
| code in strings, such as `inspect eval "GPUI.Runtime..."` | the same with `Hob` | the compiler can't find these |
| **Messages and errors** | | |
| `{:gpui, source, update}` | `{:hob, source, update}` | what a process subscribed to a runtime receives |
| `{:gpui, ui, {:event, event}}` | `{:hob, ui, {:event, event}}` | in tests with `Hob.Test, native: ...` |
| `{:gpui_reload, ...}` | `{:hob_reload, ...}` | |
| error strings `"gpui_runtime_stopped"`, `"gpui_command_timeout"` and others that start with `gpui_` | `"hob_runtime_stopped"`, `"hob_command_timeout"`, ... | `:runtime_stopped` and `:timeout`, which some calls return instead, are unchanged |
| the atom `:gpui_runtime_stopped`, from `GPUI.Stream` | `:hob_runtime_stopped` | |
| "GPUI ..." in log lines and exception texts | "Hob ..." | for tests that match them |
| **Environment** | | an old name is ignored without an error |
| `GPUI_INSPECT`, `GPUI_INSPECT_FILE`, `GPUI_HEADLESS`, `GPUI_STUBS`, `GPUI_SECRET_...` | `HOB_...` with the same ending | a missed `GPUI_HEADLESS` opens real windows |
| `GPUI_SMOKE_DATA_DIR`, `GPUI_SMOKE_JOB`, `GPUI_SCREENSHOTS_DIR`, `GPUI_UPDATE_SCREENSHOTS`, `GPUI_CRASH_DIR`, `GPUI_DEV_...` | the same | |
| `GPUI_BUILD_FROM_SOURCE`, `GPUI_SKIP_NATIVE`, `GPUI_NATIVE_HOST` | the same | |
| `GPUI_X11_SCALE_FACTOR`, `GPUI_LEAK_DETECTION` and others of the toolkit | unchanged | read by Zed's crates or by our patches to them |
| **Tools** | | |
| `mix gpui.inspect`, `.doctor`, `.icon`, `.smoke`, `.monkey`, `.record`, `.server`, `.gen.flow_test` | `mix hob.*` | also the `gpui.inspect` alias in the app's `mix.exs` |
| the MCP server added as `gpui` | add it again as `hob` | the command is what `mix hob.server` prints |
| `_build/gpui_smoke`, `_build/gpui_monkey`, `_build/gpui_screenshots` | `_build/hob_smoke`, `_build/hob_monkey`, `_build/hob_screenshots` | CI steps that upload them |
| crash reports `<temp dir>/gpui-crashes/gpui-crash-*.txt` | `<temp dir>/hob-crashes/hob-crash-*.txt` | likewise |

Both ends of a remote display have to move together: a hob display doesn't accept a GPUI session,
nor the other way round.

## What stays

- Templates apart from the sigil: tags, classes, `phx-*` attributes and `handle_event/3`.
- The app's own identity, so its window class, desktop entry and bundle id.
- Screenshot baselines, and recorded flows unless an `eval` step in one names `GPUI.*`.
- `:gpui_component` as the name of the native host.

## Afterwards

- Build with Rust installed. hob has no release, so the native library is always compiled from
  source; `mix hob.doctor` says what is missing.
- Look for what is left: `grep -rniI gpui --exclude-dir={deps,_build,.git} .` The crate names and
  `:gpui_component` are right as they are.
- Delete `deps/gpui*` and `_build/*/lib/gpui*`, and run `mix deps.clean --unlock --unused`.
- Delete the old cache folder, which nothing reads any more: `~/.cache/gpui` on Linux,
  `~/Library/Caches/gpui` on macOS, `%LOCALAPPDATA%\gpui` on Windows. It holds traces, crash reports
  and the addresses of running apps. Quit apps that still use the fork first.

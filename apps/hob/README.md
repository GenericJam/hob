# Hob

**Native desktop applications in Elixir, rendered by [GPUI](https://www.gpui.rs).**

Hob keeps application state, window topology, UI declarations, and event
handling in Elixir. Rust owns the native event loop, windows, rendering, focus,
IME, accessibility, and latency-sensitive interaction. Conventional controls
are provided separately by `hob_components`
and rendered with
[`gpui-component`](https://github.com/longbridge/gpui-component).

> **Elixir owns the application. GPUI owns the native interaction. Snapshots
> connect them.**

One declarative application can run against a local native display, a
deterministic test display, or a native display on another machine.

It runs on x86-64 Linux, Apple silicon macOS and x86-64 Windows. See
[Platform support and development status](guides/internals/platform-support.md).

## Your first window

You need Elixir 1.20 or later. Make a project with a supervision tree, `mix new counter --sup`, and
change three files.

1. Add hob's packages in `mix.exs`. This is a release candidate: names can still change before 0.1.0.

```elixir
defp deps do
  [
    {:hob, "~> 0.1.0-rc.1"},
    {:hob_components, "~> 0.1.0-rc.1"},
    {:hob_native, "~> 0.1.0-rc.1"}
  ]
end
```

2. Put a view and an application in `lib/counter_app.ex`:

```elixir
defmodule CounterView do
  use Hob.View
  alias Hob.UI

  def render(assigns) do
    ~HOB"""
    <div class="flex grow flex-col items-center justify-center w-full gap-4 bg-slate-950">
      <text class="text-3xl font-semibold text-white">Count: {assigns.count}</text>
      <UI.button id="increment" label="Increment" variant="primary" phx-click="increment" />
    </div>
    """
  end

  def handle_event("increment", _event, assigns) do
    {:noreply, %{assigns | count: assigns.count + 1}}
  end
end

defmodule CounterApp do
  use Hob.Application

  def mount(_args) do
    {:ok,
     [
       window "Counter" do
         size(420, 280)
         root(CounterView, count: 0)
       end
     ]}
  end
end
```

3. Start the application in `lib/counter/application.ex`:

```elixir
children = [CounterApp]
```

`mix deps.get` and then `mix run --no-halt` opens the window. 0.1.0-rc.1 itself also needs this line in
`config/config.exs`, or it stops with "argument error"; later versions don't:
`config :hob_native, Hob.Native, host: :gpui_component`.

`assigns` remains authoritative Elixir state. Pointer, keyboard, and accessible
activation return through the same typed event path; Rust does not become a
second application state system.

`hob_native` downloads its library ready-made for macOS on Apple silicon, for Linux on x86-64
with glibc, and for Windows on x86-64. Elsewhere it is built from source, which needs Rust
1.100 and the system's build tools and takes several minutes the first time; `mix hob.doctor`
says what is missing. The library for Linux needs glibc 2.35 or newer (Ubuntu 22.04, Debian 12).
With an older one it doesn't load: set `HOB_BUILD_FROM_SOURCE=1` before you compile.
A renderer-independent application or remote server needs only `:hob`, and no Rust.

Run the progressive examples from the repository:

```bash
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/01_hello_window.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/02_events.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/03_supervised_updates.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/04_controlled_form.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/05_multiple_windows.exs
```

See [Your first application](guides/getting-started/first-application.md) for supervision,
controlled components, event handling, and native prerequisites.

## Why Hob

- **Native, not a web view.** GPUI provides native layout, text shaping,
  windows, focus, platform input, and AccessKit semantics without a DOM or
  embedded browser runtime.
- **Declarative, not raw Rust bindings.** Elixir renders bounded, serializable
  snapshots; displays interpret them and return strict typed events.
- **OTP remains the application runtime.** Controlled values stay in Elixir.
  Native code retains only interaction mechanics such as focus, IME, text
  selection, drag sessions, and measurement.

## One application, multiple displays

```text
Hob.Application
        │
        ▼
Hob.WindowSpec
        │
        ▼
Hob.Session ──────► Hob.Snapshot
                          │
             ┌────────────┼────────────┐
             ▼            ▼            ▼
       Native display  Test display  Remote display
```

A native display presents real windows. A test display makes view behavior
deterministic without Rust or a display server. The remote protocol can keep
the authoritative session on one machine while another presents its native
windows. Dynamic multi-window topology remains snapshot-driven in every mode.

See [Sessions, snapshots, and displays](guides/concepts/sessions-snapshots-and-displays.md),
[Remote displays](guides/remote/remote-displays.md), and
[Testing Hob applications](guides/testing/overview.md).

## Highlights

- **Persistent native text:** Rope buffers, zero-based UTF-16 positions,
  revisioned atomic transactions, plural selections, undo/redo, IME, shaped
  style runs, and asynchronous geometry. `<text_surface>` supports editors and
  auto-growing composers without moving document policy into Rust.
- **Rich virtualized content:** variable-height collections preserve scroll
  anchors while items are prepended or remeasured; selectable rich text adds
  native shaping, clipboard behavior, and keyboard-activatable opaque links.
- **Native semantics across displays:** accessibility roles and states, stable
  identities, bounded clipboard/file/drop values, and unified pointer,
  keyboard, and AccessKit activation all travel through renderer-independent
  snapshots and typed events.
- **A small handwritten native core:** RustQ generates Rustler declarations,
  decoders, renderer and style dispatch, and registry glue from the Elixir
  schema. Handwritten Rust is reserved for platform integration,
  reconciliation, and latency-sensitive native mechanics.

Read more in [Editable text internals](guides/internals/editable-text-internals.md),
[Accessibility internals](guides/internals/accessibility.md),
and [UI components](guides/ui/components.md).

## Examples

| Example | What it demonstrates |
| --- | --- |
| [Rich transcript](examples/features/rich_transcript.exs) | Variable-height virtualization, selectable rich text, links, and a native composer |
| [BEAM Control Room](examples/beam_control_room/README.md) | Supervised runtime sampling driving controlled native views |
| [Image Lab](examples/image_lab/README.md) | Display-side file reads, image decoding, and bounded raster resources |
| [Component Gallery](examples/component_gallery/README.md) | Canonical component states, combinations, and accessibility behavior |

Run the `hob.dev` Mix task with the larger examples for state-preserving
Elixir source reload through `Hob.Dev.Reload`. See the [examples index](examples/README.md) for the
complete catalog.

## Packages

The repository is a Mix umbrella with three independently publishable packages
and one private maintainer application:

| Package | Purpose |
| --- | --- |
| `hob` | Renderer-independent applications, sessions, snapshots, schemas, remote displays, and test APIs |
| `hob_components` | Conventional declarative controls backed by `gpui-component` |
| `hob_native` | The native library, with a vanilla and a `gpui-component` host |
| Root tooling | Private RustQ generation, repository checks, native testing, and release validation |

RustQ runs only in the source umbrella. Generated Elixir and Rust are committed, so
an app's build doesn't run it.

## A smaller library, without controls

The library has the controls of `hob_components` (`UI.button`, `UI.input`, ...). An app that uses none
of them can take one that is about 5 MB smaller to download:

```elixir
# config/config.exs
config :hob_native, Hob.Native, host: :vanilla
```

A window with a control then stops the app, with a message that names it. Sessions without a
window, remote servers and `Hob.Test` need no native library and no display server. See
[Native builds and deployment](guides/deployment/native-builds.md).

## Documentation

- [Documentation home](guides/documentation.md)
- [Your first application](guides/getting-started/first-application.md)
- [UI components](guides/ui/components.md)
- [Templates and elements](guides/ui/templates-and-elements.md)
- [Forms and controls](guides/ui/forms-and-controls.md)
- [Collections and data views](guides/ui/collections-and-data-views.md)
- [Text and editing](guides/ui/text-and-editing.md)
- [Editable text surfaces](guides/ui/editable-text.md)
- [Layout, styling, and presentation](guides/ui/layout-styling-and-presentation.md)
- [Presentation primitives](guides/ui/presentation-primitives.md)
- [Commands and keyboard shortcuts](guides/ui/commands-and-shortcuts.md)
- [Overlays and menus](guides/ui/overlays-and-menus.md)
- [Testing Hob applications](guides/testing/overview.md)
- [Application tests](guides/testing/application-tests.md)
- [Deterministic native tests](guides/testing/native-tests.md)
- [Desktop E2E and visual evidence](guides/testing/desktop-e2e.md)
- [Platform support and development status](guides/internals/platform-support.md)
- API reference: `mix docs` in `apps/hob`

## Development

```bash
mix deps.get
mix hob.test.packages
mix ci
MIX_ENV=e2e xvfb-run -a dbus-run-session -- mix test --only e2e apps/hob_native/test/e2e
```

`mix hob.test.packages` builds the three public Hex payloads and compiles their
exact unpacked contents in clean downstream consumers, with repository-only
tooling and Cargo unavailable. `mix ci` includes this package-isolation gate and
covers Elixir, generated Rust freshness, Cargo feature matrices,
Clippy, native unit tests, Dialyzer, Credo, duplication, and architecture
checks. Hosted push validation splits the renderer-independent and native
checks; the full native interaction and release-package suite is an explicit
`Release candidate` workflow rather than a scheduled or per-push job. See
[Testing Hob applications](guides/testing/overview.md) for native
Xvfb/Lavapipe interaction coverage.

## License

MIT

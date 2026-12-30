# Your first application

Hob keeps application state in ordinary Elixir processes and uses a display to
present serializable snapshots. A local application combines one or more
`Hob.View` modules, a `Hob.Application`, and an OTP-supervised `Hob.Runtime`.

## Prerequisites

Hob requires Elixir 1.20 or later. Native Linux builds require Rust and the XKB
development packages:

```bash
sudo apt-get install libxkbcommon-dev libxkbcommon-x11-dev
```

Enable the native display outside tests in your application's configuration:

```elixir
# config/config.exs
config :hob_native, build_native: config_env() != :test
config :hob_native, Hob.Native, host: :gpui_component
```

This keeps renderer-independent tests free of Rust and native-library
requirements. If `fontconfig.pc` is unavailable for a native build, compile
with:

```bash
RUST_FONTCONFIG_DLOPEN=1 mix compile
```

`mix hob.doctor` checks these prerequisites, the built NIF and the application's
identity and icon, and prints a fix for each problem it finds.

## Run the examples

The getting-started examples form a short progression:

```bash
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/01_hello_window.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/02_events.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/03_supervised_updates.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/04_controlled_form.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/getting_started/05_multiple_windows.exs
```

- **Hello Window** introduces a view, an application, and supervision.
- **Focus Timer** combines controlled events with periodic OTP messages.
- **Settings Form** demonstrates native controls, validation state, dynamic
  styling, and a controlled dialog.

Their application modules live under `examples/getting_started/support/`, so
they can also be loaded without starting a native display and tested through
`Hob.Test`.

## Define a view

A view renders a `%Hob.Element{}` tree from assigns. The `~HOB` sigil accepts
HEEx-shaped tags, expressions, aliases, native components, and named slots.

```elixir
defmodule MyApp.WelcomeView do
  use Hob.View

  @impl Hob.View
  def render(_assigns) do
    ~HOB"""
    <div class="flex flex-col items-center justify-center gap-4 p-8 bg-slate-900">
      <text class="text-white text-3xl font-semibold">Hello from the BEAM</text>
      <text class="text-green-500">● Runtime connected</text>
    </div>
    """
  end
end
```

## Define an application

An application's `mount/1` callback returns its initial windows. Each root view
owns its own assigns.

```elixir
defmodule MyApp.Desktop do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window "My application" do
         size(520, 320)
         root(MyApp.WelcomeView)
       end
     ]}
  end
end
```

Using the application module as a child starts a `Hob.Runtime` with the native
display by default:

```elixir
Supervisor.start_link([MyApp.Desktop], strategy: :one_for_one)
```

Pass runtime options through the normal `{module, options}` child form when the
application needs mount arguments, a registered runtime, or a custom display:

```elixir
children = [
  {MyApp.Desktop,
   name: MyApp.Runtime,
   args: %{account_id: account_id},
   display: Hob.Display.Native,
   poll_interval: 16}
]

Supervisor.start_link(children, strategy: :one_for_one)
```

## Identity and icon

An application names itself with `identity/0`: a reverse-DNS id (the Linux window
class and desktop entry name) and a display name.

```elixir
@impl Hob.Application
def identity do
  Hob.Application.Identity.new!(id: "com.example.my-app", name: "My App")
end
```

`priv/branding/` is where an application keeps its branding assets. Its icon is one
master image, `priv/branding/icon.png`: a square PNG, 1024×1024 recommended. An
optional `priv/branding/icon-small.png` next to it (a square PNG, at least 32×32) is
used for every icon size of 32 px and below, both at runtime and when packaging;
sizes above 32 px use the master. This follows mob, whose apps keep a 1024×1024
`icon_source.png` and run `mix mob.icon --source PATH`; here the task is `mix hob.icon`,
run from the project root:

```sh
mix hob.icon --source artwork/icon-1024.png        # check and install the master
mix hob.icon --small-source artwork/icon-small.png # check and install the small icon
mix hob.icon                                       # check the installed icon(s)
```

It decodes each image with Hob's native library (`hob_native`) as the running app
will, refuses one it can't decode, isn't square or is smaller than 256×256 (32×32 for
the small icon), and warns below 1024×1024 for the master. Nothing else is needed:
with an identity, Hob finds the icon (and optional small icon) in the application's
`priv` (in development builds and releases alike) and scales it to what each platform
asks for while the app runs. On Windows each window gets it as its big and small icon
at the window's DPI (title bar, taskbar, Alt+Tab), instead of the icon of the
executable running the VM (`erl.exe` in development); X11 windows get it as their
window icon; on macOS it becomes the Dock icon. Wayland reads the icon from the desktop
entry named by the identity's id.

To use another file, or a directory of the same artwork at several sizes (each use
takes the size that fits it best), set `icon:` with paths relative to the
application's directory (and optionally `small_source:` for sizes of 32 px and below):

```elixir
Hob.Application.Identity.new!(
  id: "com.example.my-app",
  name: "My App",
  icon: Hob.Application.Icon.new!(source: "priv/branding/icons", description: "My App icon")
)
```

An icon that is missing or can't be decoded is logged as a warning and the platform's
default stays.

### Packaging icons

Packaged builds carry the icon in each platform's own form: an icon resource in the
Windows executable, an `.icns` in the macOS app bundle, theme icons for the Linux
desktop entry. `--platforms` makes them from the master (and from
`priv/branding/icon-small.png` for sizes of 32 px and below when present), as mob's
`mix mob.icon` makes every platform's sizes from `icon_source.png`:

```sh
mix hob.icon --platforms                       # from the installed icon(s)
mix hob.icon --source artwork/icon-1024.png --small-source artwork/icon-small.png --platforms
mix hob.icon --platforms --out dist/icons --name com.example.my-app
```

It writes `priv/branding/generated/` (or the `--out` directory):

- `icon.ico`: 16, 24, 32, 48, 64 and 256 px (16, 24 and 32 from the small icon when
  present);
- `icon.icns`: PNG entries from 16 to 1024 px, Retina variants included (`icp4`, `icp5`
  and `ic11` at 16 and 32 px from the small icon when present; `icp6` and `ic12` at
  64 px and larger from the master);
- `hicolor/<N>x<N>/apps/<id>.png`: 16, 32, 48, 64, 128, 256 and 512 px (16 and 32 from
  the small icon when present), named after the identity's id (`--name` names them in a
  project without one).

The images are scaled by the native library, as the running app scales them, and
nothing is written when an image is refused. Run it again after changing either icon
and commit the results with it; see
[Native builds and deployment](../deployment/native-builds.md#application-icons) for
how release tooling uses them.

## Controlled events

Interactive native controls are controlled by root-view assigns:

```elixir
<Hob.UI.field
  label="Display name"
  required={true}
  help="Used in shared workspace activity."
  error={assigns.errors[:name]}
>
  <Hob.UI.input
    id="display-name"
    label="Display name"
    value={assigns.name}
    focus_request={assigns.name_focus_request}
    phx-change="name_changed"
    phx-submit="save"
  />
</Hob.UI.field>
```

```elixir
@impl Hob.View
def handle_event("name_changed", %{value: name}, assigns),
  do: {:noreply, %{assigns | name: name}}
```

`phx-submit` is optional and emits Enter activation with the input's current
string value. Increment `focus_request` when an application-owned transition,
such as failed validation, should move native focus back to the input.

Stable string IDs preserve native focus, editing state, popup state, and
selection across snapshots. Duplicate IDs are rejected before reaching a
display.

## Updates from OTP processes

Views can also handle application messages independently of pointer and keyboard
input:

```elixir
@impl Hob.View
def handle_info(:tick, assigns),
  do: {:noreply, %{assigns | elapsed: assigns.elapsed + 1}}
```

A supervised worker delivers the message through the runtime:

```elixir
{:ok, _snapshot} = Hob.Runtime.send_view(MyApp.Runtime, 1, :tick)
```

`send_view/3` updates the selected root view, synchronizes the display, and
publishes the same typed runtime update used by other state transitions. It
returns once the display holds the new tree; the window draws it on its next frame
(`Hob.Runtime.await_frame/3` waits for that frame). The Focus Timer shows this
pattern with a `GenServer` using `Process.send_after/3`.

## Test without a native window

The examples use normal application modules, so the same behavior can be tested
without a NIF or display server:

```elixir
defmodule MyApp.TimerTest do
  use Hob.Test, async: true

  test "advances from an OTP message" do
    runtime = start_runtime!(GettingStarted.FocusTimer.App, args: %{seconds: 2})

    click(runtime, "start")
    send_view(runtime, :tick)

    assert %{remaining: 1, status: :running} = assigns(runtime)
  end
end
```

Continue with [UI components](components.html),
[Overlays and menus](overlays-and-menus.html), [Testing Hob applications](overview.html),
and [Sessions, snapshots, and displays](sessions-snapshots-and-displays.html).

# Your first application

A window is a module that says what is in it and what a click does. This guide makes a list of tasks
with one, `Hob.Window`. That is hob's new way to make windows. It is tried on Linux (X11), its
menus and file dialogs on Windows and a Mac too, and some things are still missing: `Hob.Native.GPUI` lists them.
The other way is
[further down](#an-application-with-views).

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
```

This keeps renderer-independent tests free of Rust and native-library
requirements. If `fontconfig.pc` is unavailable for a native build, compile
with:

```bash
RUST_FONTCONFIG_DLOPEN=1 mix compile
```

`mix hob.doctor` checks these prerequisites, the built NIF and the application's
identity and icon, and prints a fix for each problem it finds.

## A window

Make a project with `mix new todo --sup` and add hob's packages, as in
[the README](readme.html#your-first-window). Then put the window in `lib/todo/window.ex`:

```elixir
defmodule Todo.Window do
  use Hob.Window, title: "To-do", size: {420, 560}

  import Hob.UI

  @impl true
  def mount(_args, _session, socket) do
    {:ok, assign(socket, draft: "", tasks: [], next_id: 1)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-4 p-4">
      <div class="flex gap-2">
        <div class="grow">
          <.input
            id="draft"
            label="New task"
            placeholder="What is to be done?"
            value={@draft}
            on_change={:draft}
            on_submit={:add}
          />
        </div>
        <.button id="add" variant="primary" disabled={@draft == ""} on_click={:add}>Add</.button>
      </div>
      <text :if={@tasks == []} class="text-muted-foreground">Nothing to do</text>
      <div
        :for={task <- @tasks}
        class={["flex items-center justify-between gap-2", task.done && "opacity-50"]}
      >
        <.checkbox id={"done-#{task.id}"} checked={task.done} on_change={{:done, task.id}}>
          {task.title}
        </.checkbox>
        <.button id={"delete-#{task.id}"} on_click={{:delete, task.id}}>Delete</.button>
      </div>
      <text :if={@tasks != []} class="text-sm text-muted-foreground">
        {Enum.count(@tasks, & &1.done)} of {length(@tasks)} done
      </text>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :draft, draft}, socket) do
    {:noreply, assign(socket, draft: draft)}
  end

  def handle_info({:submit, :add, _draft}, socket), do: {:noreply, add(socket)}
  def handle_info({:click, :add, _info}, socket), do: {:noreply, add(socket)}

  def handle_info({:change, {:done, id}, done}, socket) do
    set = fn task -> if task.id == id, do: %{task | done: done}, else: task end
    {:noreply, update(socket, :tasks, &Enum.map(&1, set))}
  end

  def handle_info({:click, {:delete, id}, _info}, socket) do
    {:noreply, update(socket, :tasks, &Enum.reject(&1, fn task -> task.id == id end))}
  end

  defp add(%{assigns: %{draft: ""}} = socket), do: socket

  defp add(%{assigns: %{draft: draft, tasks: tasks, next_id: id}} = socket) do
    task = %{id: id, title: draft, done: false}
    assign(socket, draft: "", tasks: tasks ++ [task], next_id: id + 1)
  end
end
```

Say who the app is, in `lib/todo/windows.ex`:

```elixir
defmodule Todo.Windows do
  use Hob.Windows, otp_app: :todo, name: "To-do", id: "com.example.todo"
end
```

`name` is what people read, in the menus for one. The system knows the app by its `id`. Before you give
the app to anyone, put a domain of yours for `com.example`, or `io.github.YOUR_NAME`, and don't change it
after that.

Open the window when the application starts, in `lib/todo/application.ex`:

```elixir
defmodule Todo.Application do
  use Application

  @impl true
  def start(_type, _args) do
    children = [{Todo.Windows, open: [{:main, Todo.Window}]}]
    Supervisor.start_link(children, strategy: :one_for_one, name: Todo.Supervisor)
  end
end
```

Put it last among the children: a window may need what starts before it, such as a database.

`mix run --no-halt` shows it. What happens there:

- **`mount/3` makes the first assigns**, the window's state. `assign` and `update` change them.
- **`render/1` draws the window from them**, again after every message that changed something. `@tasks` is
  `assigns.tasks`. `<.button>` is `button/1` of `Hob.UI`. In a list of classes, `nil` and `false` count for
  nothing. See [Templates and elements](templates-and-elements.html).
- **An event is a message.** `on_click={:add}` sends `{:click, :add, info}` and `on_change={:draft}` sends
  `{:change, :draft, value}`. Enter in the field sends `{:submit, :add, value}`, from `on_submit={:add}`.
  [Events of a window](events.html) has them all. What stands in the braces is up to you: `{:delete, task.id}` says which task.
- **A field shows what is in the assigns.** `value={@draft}` empties it once the task is added.
- **The windows in `open:` are there from the start,** and again if `Todo.Windows` has crashed and its
  supervisor restarts it. `Todo.Windows.open(:about, Todo.About)` opens another at any time. A window reads
  what it shows in `mount/3`, from a file or a database: after a crash its assigns are gone.
- **The window is a process**, so a message from another process, a timer or a PubSub topic comes to the same
  `handle_info/2`.

Closing the last window ends the app, and `mix run` with it. On macOS the app stays, as apps do there, and a
click on the Dock opens the window again. In `iex -S mix` it stays too: `Todo.Windows.reopen()` opens the
window again. Another wish goes beside `open:`, as `on_last_window_closed: :stay` (`Hob.Windows`).

[Windows and their processes](processes.html) has the rest: more
windows, slow work, a window that asks before it closes, and what happens after a crash.

## Test it

`Hob.Test` opens the window without a screen. This is `test/todo/window_test.exs`:

```elixir
defmodule Todo.WindowTest do
  use Hob.Test, async: true

  test "adds a task and marks it as done" do
    window = open_window!(Todo.Window)
    assert text(window) =~ "Nothing to do"

    window |> change(:draft, "Buy milk") |> click(:add)
    assert %{draft: "", tasks: [%{id: 1, title: "Buy milk"}]} = assigns(window)

    change(window, {:done, 1}, true)
    assert text(window) =~ "1 of 1 done"
  end

  test "Enter adds a task too, and Delete takes it away" do
    window = open_window!(Todo.Window)

    window |> change(:draft, "Water the plants") |> dispatch({:submit, :add, "Water the plants"})
    assert text(window) =~ "Water the plants"

    click(window, {:delete, 1})
    assert text(window) =~ "Nothing to do"
  end
end
```

`mix test` starts the application as well. So that its own window needs no screen either, add this to
`config/config.exs`:

```elixir
if config_env() == :test do
  config :todo, Todo.Windows, native: Hob.Test.Native
end
```

[Application tests](application-tests.html) has the other helpers. More small windows are in
`apps/hob/examples/getting_started` of hob's repository.

## An application with views

The older way has menus, file dialogs and a display on another machine. Its application state is in ordinary
Elixir processes too, and a display presents snapshots of it. An app has one or more `Hob.View`
modules, a `Hob.Application`, and an OTP-supervised `Hob.Runtime`.

### Run the examples

```bash
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/hello_window.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/focus_timer.exs
RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/controlled_form.exs
```

- **Hello window** introduces a view, an application, and supervision.
- **Focus timer** combines controlled events with periodic OTP messages.
- **Controlled form** demonstrates native controls and validation.

Their application modules live under `examples/with_views/support/`, so
they can also be loaded without starting a native display and tested through
`Hob.Test`.

### Define a view

A view renders a `%Hob.Element{}` tree from assigns. The `~HOB` sigil accepts
HEEx-shaped tags, expressions, aliases, native components, and named slots.
In an expression `@name` is `assigns.name`, as in HEEx.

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

### Define an application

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

### Controlled events

Interactive native controls are controlled by root-view assigns:

```elixir
<Hob.UI.field
  label="Display name"
  required={true}
  help="Used in shared workspace activity."
  error={@errors[:name]}
>
  <Hob.UI.input
    id="display-name"
    label="Display name"
    value={@name}
    focus_request={@name_focus_request}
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

### Updates from OTP processes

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

### Test without a native window

The examples use normal application modules, so the same behavior can be tested
without a NIF or display server:

```elixir
defmodule MyApp.TimerTest do
  use Hob.Test, async: true

  test "advances from an OTP message" do
    runtime = start_runtime!(WithViews.FocusTimer.App, args: %{seconds: 2})

    click(runtime, "start")
    send_view(runtime, :tick)

    assert %{remaining: 1, status: :running} = assigns(runtime)
  end
end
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

Continue with [UI components](components.html),
[Overlays and menus](overlays-and-menus.html), [Testing Hob applications](overview.html),
and [Sessions, snapshots, and displays](sessions-snapshots-and-displays.html).

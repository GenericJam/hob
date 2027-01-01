# Plugins

A plugin is a package that adds something to an app: a service such as a password store, a
rectangle in the window drawn by something else, or windows and components in Elixir. It is an
ordinary dependency with one extra file, `priv/hob_plugin.exs`, that describes it.

## Using one

Add the package to `deps`, then activate it:

```elixir
# config/config.exs
config :hob, :plugins, [:hob_secure_store]
```

hob ignores a plugin that isn't in this list. Start the plugins before the windows that use them:

```elixir
children = [Hob.Plugin, MyApp.Windows]
```

If a manifest has a problem, or two plugins can't be used together, the app doesn't start and the
error lists everything that is wrong. If a plugin fails on this machine, the app runs without it:

```elixir
iex> Hob.Plugin.list()
[%{name: :hob_secure_store, version: "0.1.0", kind: :service, status: :running, error: nil, ...}]
```

`status` is `:running`, `:failed` (with the reason in `error`) or `:stopped`, for a plugin whose
processes crashed too often. The log says why they did.

## Writing one

The manifest is one map:

```elixir
%{
  plugin_spec_version: 1,
  name: :hob_camera,
  kind: :service,
  description: "Takes pictures with the webcam.",
  nifs: [HobCamera.NIF],
  selftest: HobCamera.SelfTest,
  supervised: [HobCamera.Devices],
  packaging: %{
    macos: %{
      info_plist: %{"NSCameraUsageDescription" => "The camera is used to take pictures."},
      entitlements: %{"com.apple.security.device.camera" => true}
    },
    windows: %{capabilities: ["webcam"]},
    linux: %{debian_packages: ["libv4l-0"]}
  }
}
```

It is data, not code. Nothing in it is run, so there are no function calls, variables or `<>`, and
the modules in it must be the plugin's own.

| Field | |
|---|---|
| `plugin_spec_version` | `1` |
| `name` | The package's application name |
| `kind` | `:elixir`; `:service`, which has `nifs` and draws nothing; or `:surface`, which has `surfaces` |
| `description` | One sentence |
| `nifs` | The modules that load native code |
| `surfaces` | What it can draw: `[%{name: "plot", module: HobPlot.Surface}]`. Names are unique in an app |
| `on_start` | A module whose `on_start/0` runs once, before the children |
| `supervised` | Modules to start as children, each with `[]` as its argument |
| `selftest` | A module that proves the plugin works |
| `packaging` | What the packaged app needs, below |

The first four are required, and `nifs` or `surfaces` if the kind says so.

`on_start/0` returns `:ok` or `{:error, reason}`, and an error means the plugin doesn't start
(`@behaviour Hob.Plugin`). The app waits for it, so keep it short: hob stops a plugin that hasn't
started after ten seconds, and starts the app without it. Put processes in `supervised`
rather than in the package's own application: that starts whether or not the plugin is activated.

### Controls

A package whose functions are controls, such as `<HobDials.gauge ...>`, can have their names checked while
the app is compiled, as those of `Hob.UI` are. Its module says which attributes and slots each one takes:

```elixir
defmodule HobDials do
  @behaviour Hob.Template.Control

  alias Hob.Template.Control

  @controls %{
    gauge: %Control{
      attributes: [:id, :label, :value, :max, :on_change],
      required: [:id, :label, :value]
    }
  }

  @impl Control
  def __controls__, do: @controls
end
```

An event is listed under one name: `:on_change` stands for `phx-change` too. `Hob.Template.Control` has the
rest: slots, one of several names, and what stands between the tags.

### Packaging

| Under | Fields |
|---|---|
| `macos` | `info_plist`, `entitlements`, `libraries` |
| `windows` | `capabilities` and `restricted_capabilities` (MSIX), `libraries` |
| `linux` | `debian_packages`, `libraries` |

`libraries` are files in the plugin, such as `"priv/native/libpdfium.dylib"`, that have to be
signed and shipped. `Hob.Plugin.Packaging.merge/1` combines the facts of every activated plugin.
Usage descriptions for the same key are joined into one text and lists are united; any other
difference is a conflict that names both plugins.

### Self-test

```elixir
defmodule HobCamera.SelfTest do
  @behaviour Hob.Plugin.SelfTest

  @impl true
  def run(%{platform: _linux_macos_or_windows}) do
    case HobCamera.NIF.devices() do
      {:ok, []} -> {:skip, :needs_hardware}
      {:ok, _devices} -> :pass
    end
  end
end
```

It must get an answer from the native code; that a module loads proves nothing. Anything but
`:pass`, `{:skip, why}` or `{:fail, why}` is a failure, and so is a crash. To run it:

```elixir
{:ok, [camera]} = Hob.Plugin.load([:hob_camera])
Hob.Plugin.SelfTest.run(camera)
```

`Hob.Plugin.load/1` also checks the manifest, so `assert {:ok, _} = Hob.Plugin.load([:hob_camera])`
is the first test to write.

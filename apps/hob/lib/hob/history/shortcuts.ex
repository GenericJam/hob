defmodule Hob.History.Shortcuts do
  @moduledoc """
  Platform keyboard and mouse shortcuts for back and forward history, as plain data.

  The table follows each desktop's own convention:

  - macOS: `Cmd+[` / `Cmd+]` and mouse navigation buttons (buttons 3 / 4 in AppKit).
  - Windows: `Alt+Left` / `Alt+Right` and mouse navigation buttons (`XBUTTON1` / `XBUTTON2`).
  - Linux: `Alt+Left` / `Alt+Right` and mouse navigation buttons (X11 8 / 9; Wayland `BTN_BACK` /
    `BTN_SIDE` and `BTN_FORWARD` / `BTN_EXTRA`).

  Things that may surprise you:

  - `:shortcut` is written as `Hob.Menu` writes them, with `primary` for Command on macOS
    (`"primary-["`), so it can be given to a menu item as it is. A window command can't have
    it yet: `Hob.Command` and `window_codec.rs` refuse `[` and `]`.
  - On macOS, `Cmd+Left` / `Cmd+Right` are intentionally not listed because text inputs bind
    them to line navigation.
  - Mouse navigation buttons are mapped by GPUI's platform crates to
    `MouseButton::Navigate(NavigationDirection::Back | Forward)`, but `Hob.Native` does not
    yet define an event tuple to deliver them to Elixir.
  - `gpui-base`'s text input also binds `cmd-[` (`Outdent`) and `cmd-]` (`Indent`) on macOS,
    so keyboard dispatch should let focused editors keep those keys when appropriate.
  """

  @type platform :: :macos | :windows | :linux
  @type action :: :back | :forward
  @type mouse_button :: :back | :forward

  @type keyboard_binding :: %{
          action: action(),
          kind: :keyboard,
          shortcut: String.t(),
          label: String.t()
        }

  @type mouse_binding :: %{
          action: action(),
          kind: :mouse,
          button: mouse_button(),
          label: String.t()
        }

  @type binding :: keyboard_binding() | mouse_binding()

  @mouse_bindings [
    %{action: :back, kind: :mouse, button: :back, label: "Mouse Back"},
    %{action: :forward, kind: :mouse, button: :forward, label: "Mouse Forward"}
  ]

  @alt_arrow_bindings [
    %{action: :back, kind: :keyboard, shortcut: "alt-left", label: "Alt+Left"},
    %{action: :forward, kind: :keyboard, shortcut: "alt-right", label: "Alt+Right"}
    | @mouse_bindings
  ]

  @table %{
    macos: [
      %{action: :back, kind: :keyboard, shortcut: "primary-[", label: "⌘["},
      %{action: :forward, kind: :keyboard, shortcut: "primary-]", label: "⌘]"}
      | @mouse_bindings
    ],
    windows: @alt_arrow_bindings,
    linux: @alt_arrow_bindings
  }

  @doc "Returns the full shortcut table keyed by `:macos`, `:windows`, and `:linux`."
  @spec table() :: %{platform() => [binding()]}
  def table, do: @table

  @doc "Returns the bindings for `platform`."
  @spec for_platform(platform()) :: [binding()]
  def for_platform(platform) do
    case Map.fetch(@table, platform) do
      {:ok, bindings} -> bindings
      :error -> raise ArgumentError, "unknown platform: #{inspect(platform)}"
    end
  end

  @doc "Returns the bindings for `platform` and `action` (`:back` or `:forward`)."
  @spec for_platform(platform(), action()) :: [binding()]
  def for_platform(platform, action) when action in [:back, :forward] do
    platform |> for_platform() |> Enum.filter(&(&1.action == action))
  end

  @doc "Returns the keyboard binding for `platform` and `action`."
  @spec keyboard(platform(), action()) :: keyboard_binding()
  def keyboard(platform, action) when action in [:back, :forward] do
    platform |> for_platform(action) |> Enum.find(&(&1.kind == :keyboard))
  end

  @doc "Returns the mouse binding for `platform` and `action`."
  @spec mouse(platform(), action()) :: mouse_binding()
  def mouse(platform, action) when action in [:back, :forward] do
    platform |> for_platform(action) |> Enum.find(&(&1.kind == :mouse))
  end

  @doc "Maps an Erlang `:os.type/0` tuple to a platform; any other Unix is like Linux, as in `Hob.Menu`."
  @spec platform_for(term()) :: platform()
  def platform_for({:unix, :darwin}), do: :macos
  def platform_for({:win32, _name}), do: :windows
  def platform_for(_os_type), do: :linux

  @doc "Returns the shortcut table platform for the current host OS."
  @spec platform() :: platform()
  def platform, do: platform_for(:os.type())
end

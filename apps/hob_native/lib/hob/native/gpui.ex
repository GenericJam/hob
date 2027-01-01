defmodule Hob.Native.GPUI do
  @moduledoc """
  The windows of `Hob.Windows` on the screen, drawn by GPUI: `Hob.Native` for real.

      children = [{Notes.Windows, open: [{:main, Notes.Window}]}]

  It is what a module with `use Hob.Windows` takes by itself (`Hob.Windows`).

  A window's `c:Hob.Window.render/1` returns what `~HOB` makes, with `on_click={tag}`,
  `on_change={tag}` and the others of `t:Hob.Native.element_event/0`. GPUI starts with the first window that opens. It is one per
  VM, and `Hob.Display.Native` uses the same: started beside the windows, without a window of its
  own, that sets the app's fonts for these windows too. The theme is that of `Hob.Windows`: there is one for
  the app, and who sets it last wins.

  `HOB_HEADLESS=1` works as `Hob.Display.Native.headless?/0` says.

  ## What these windows don't have yet

  What asks for one of these fails to render, and the log says which it was, or a warning says so
  once. No control looks alive and does nothing.

  ### Pictures

  An `img` shows a `Hob.Picture`, a `Hob.Raster`, or by its name a stream of `Hob.Stream.open/2`. The
  resources and streams of `Hob.Display.Native` are for its own windows only, and so is its UI scale:
  these have that of `Hob.Windows`.

  ### Menus and dialogs

  A menu bar on Windows and Linux in a build without the component library; the shortcuts of its items
  work. The icons of menu items. A warning says so once.

  ### Tools

  `Hob.Inspector` and `mix hob.inspect` see these windows, and drive them. They can't answer a file
  dialog.

  ### Quitting

  On macOS the system is held back when the session ends (`:system`), for up to 30 seconds. On Windows
  the app is ended at once, and on Linux it stops in order: neither asks the windows. A window
  whose process hangs without dying can't be closed.
  """

  @behaviour Hob.Native

  require Logger

  alias Hob.Element.RefusedError
  alias Hob.Event.Tag
  alias Hob.Native.AppIdentity
  alias Hob.Native.Backend
  alias Hob.Native.Controls
  alias Hob.Native.Environment
  alias Hob.Native.GPUI.Events
  alias Hob.Native.GPUI.Gaps
  alias Hob.Native.GPUI.Menus
  alias Hob.Native.GPUI.Paths
  alias Hob.Native.GPUI.Places
  alias Hob.Native.GPUI.Shortcuts
  alias Hob.Native.Tools

  @default_size {800, 600}

  @impl Hob.Native
  def open(window_id, options, frame, notify) when notify == self() do
    :ok = Environment.put()

    {size, place} = Places.to_native(options, @default_size)

    window = %{
      id: window_id,
      title: options.title,
      size: Tuple.to_list(size),
      min_size: options.min_size && Tuple.to_list(options.min_size),
      resizable: options.resizable,
      chrome: options.chrome,
      lifecycle: lifecycle(options),
      commands: Shortcuts.to_payload(frame),
      release_focus: true,
      root: %{tree: frame.tree}
    }

    opened = Backend.window_process_open(window, place, Menus.to_payload(frame.menus))

    with :ok <- name_controls(opened, frame.tree),
         do: Gaps.warn_of_icons(window_id, frame.menus)
  end

  defp lifecycle(options) do
    told = [:close_request, :appearance, :state]
    if options[:tells_overflow], do: [:overflow | told], else: told
  end

  @impl Hob.Native
  def displays, do: Backend.window_process_displays()

  @impl Hob.Native
  def set_theme(appearance, colors) do
    given = fn mode -> {mode.colors, mode.overlay_opacity} end
    appearance = Atom.to_string(appearance)

    with {:ok, _done} <- Backend.app_theme(appearance, given.(colors.light), given.(colors.dark)),
         do: :ok
  end

  @impl Hob.Native
  def appearance do
    case Backend.app_theme_drawn() do
      {:ok, {"light", _colors}} -> :light
      {:ok, {"dark", _colors}} -> :dark
      {:ok, nil} -> nil
    end
  end

  @impl Hob.Native
  def keep(window_id), do: Backend.window_process_keep(window_id)

  @impl Hob.Native
  def update(window_id, frame) do
    menus = Menus.to_payload(frame.menus)

    drawn =
      Backend.window_process_update(window_id, frame.tree, Shortcuts.to_payload(frame), menus)

    with :ok <- name_controls(drawn, frame.tree),
         do: Gaps.warn_of_icons(window_id, frame.menus)
  end

  @impl Hob.Native
  def drain(window_id) do
    with {:ok, events} <- Backend.window_process_drain(window_id),
         do: {:ok, Events.from_native(events)}
  end

  @impl Hob.Native
  def focus(window_id), do: Backend.window_process_focus(window_id)

  @impl Hob.Native
  def focus_element(window_id, id), do: Backend.window_process_focus_element(window_id, id)

  @impl Hob.Native
  def ask_for_paths(window_id, kind, tag, options),
    do: Backend.window_process_ask_for_paths(window_id, Paths.to_payload(kind, tag, options))

  @impl Hob.Native
  def open_external(window_id, kind, tag, target) do
    request = %{kind: kind, tag: Tag.encode(kind, tag), target: target}
    Backend.window_process_open_external(window_id, request)
  end

  @impl Hob.Native
  def announce(window_id, text, politeness),
    do: Backend.window_process_announce(window_id, text, politeness == :assertive)

  @impl Hob.Native
  def quit_answer(answer), do: Backend.window_process_quit_answer(answer == :yes)

  @impl Hob.Native
  def follow_focus(pid), do: Backend.window_process_follow_focus(pid)

  @impl Hob.Native
  def identify(app) do
    :ok = AppIdentity.put_icon(app.icon, app.module)
    if app.id, do: AppIdentity.put(app.id, app.name), else: :ok
  end

  @impl Hob.Native
  def set_ui_scale(:system), do: set_native_ui_scale(0.0)
  def set_ui_scale(scale), do: set_native_ui_scale(scale / 1)

  defp set_native_ui_scale(scale),
    do: with({:ok, _now} <- Backend.window_process_ui_scale("set", scale), do: :ok)

  @impl Hob.Native
  def close(window_id) do
    with {:ok, waiting} <- Backend.window_process_close(window_id) do
      if waiting > 0,
        do: Logger.debug("[hob] window #{window_id} closed with #{waiting} events waiting")

      :ok
    end
  end

  @of_a_window [
    :inspect_layout,
    :inspect_window,
    :capture_window,
    :inject_input,
    :await_frame,
    :await_frame_after,
    :frame_token,
    :frame_times,
    :os_accessibility
  ]
  @of_the_app [
    :generation,
    :clock,
    :environment,
    :observe_input,
    :inject_event
  ]

  @impl Hob.Native
  def tools do
    if Tools.capture_support() == :ok,
      do: @of_a_window ++ @of_the_app,
      else: (@of_a_window -- [:capture_window]) ++ @of_the_app
  end

  @impl Hob.Native
  def tool(_window_id, :environment, [:ui_scale]) do
    with {:ok, {scale, system?}} <- Backend.window_process_ui_scale("read", 0.0),
         do: {:ok, %{ui_scale: scale, system: system?}}
  end

  def tool(window_id, :environment, [{:ui_scale, scale}]) do
    case set_ui_scale(scale) do
      :ok -> tool(window_id, :environment, [:ui_scale])
      {:error, :invalid_ui_scale} -> {:error, Hob.Windows.ui_scale_rule()}
      error -> error
    end
  end

  def tool(window_id, :generation, []), do: Backend.window_process_generation(window_id)

  def tool(window_id, request, args) do
    with {:ok, runtime} <- runtime(window_id) do
      args = if request in @of_a_window, do: [window_id | args], else: args
      apply(Tools, request, [runtime | args])
    end
  end

  @doc "Whether the windows are never shown, as `Hob.Display.Native.headless?/0` says."
  @spec headless?() :: boolean()
  defdelegate headless?(), to: Environment

  @doc """
  How many events nobody saw, over all windows since the VM started: those that were waiting when
  their window closed or its process died, and those that came after, until the next process had
  something on the screen.
  """
  @spec dropped_events() :: non_neg_integer()
  def dropped_events do
    {:ok, dropped} = Backend.window_process_dropped()
    dropped
  end

  @doc """
  How many pictures there are in this VM, and their bytes: those a process holds or a window shows
  (`Hob.Picture`). A number that only grows says that something keeps them.
  """
  @spec pictures() :: %{count: non_neg_integer(), bytes: non_neg_integer()}
  def pictures do
    {:ok, {count, bytes}} = Backend.picture_memory()
    %{count: count, bytes: bytes}
  end

  @doc """
  The native runtime of an open window, for the functions of `Hob.Native.Backend` that look at
  one, as `inspect_layout/2` and `capture_window/3`. For tests and tools.
  """
  @spec runtime(Hob.Native.window_id()) :: {:ok, reference()} | {:error, :unknown_window}
  def runtime(window_id), do: Backend.window_process_runtime(window_id)

  # A library without controls says no more than this of a tree that has one.
  defp name_controls({:error, :invalid_tree} = refused, tree) do
    with {:ok, host} <- Backend.host_info(),
         message when is_binary(message) <- Controls.refusal(tree, host) do
      raise RefusedError, message
    else
      _another_cause -> refused
    end
  end

  defp name_controls(drawn, _tree), do: drawn
end

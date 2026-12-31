defmodule Hob.Native.GPUI do
  @moduledoc """
  The windows of `Hob.Windows` on the screen, drawn by GPUI: `Hob.Native` for real.

      children = [{Hob.Windows, native: Hob.Native.GPUI, name: MyApp.Windows, app_name: "Notes"}]

  A window's `c:Hob.Window.render/1` returns what `~HOB` makes, with `on_click={tag}` and
  `on_change={tag}` (`Hob.Event.Tag`). GPUI starts with the first window that opens. It is one per
  VM, and `Hob.Display.Native` uses the same: started beside the windows, without a window of its
  own, that sets the app's theme, fonts, name and icon for these windows too. Its `:ui_scale` is
  for its own windows only.

  `HOB_HEADLESS=1` works as `Hob.Display.Native.headless?/0` says.

  ## What these windows don't have yet

    * Any event but a click, a change and the request to close. A tree that asks for another, with
      `phx-submit` or `phx-scroll` for example, fails to render, and the log says which. So does one
      with a control that would look alive and do nothing: `Hob.UI.tree/1`, a dropdown menu with an
      item to choose, a drop target or something to drag, a list or table that loads as it scrolls,
      a column that sorts, a link in rich text, a button that copies, pastes or picks a file, and a
      multi-line input whose Enter submits.
    * Menus. What `c:Hob.Window.menus/1` returns is checked, but not shown, and its shortcuts do
      nothing. A warning says so once, when a window first has some.
    * Images by `Hob.ResourceRef`, and with them streams. A tree with one fails to render too;
      `Hob.Raster` works.
    * File dialogs, announcements, `Hob.Inspector` and the UI scale, which `Hob.Runtime` has. With
      `HOB_INSPECT=1` a warning says that the inspector sees none of these windows.
    * Word of anything else about the window: that the system went dark, that it was minimized or
      moved, or that the app's last window has closed.
    * A way to close a window whose process hangs without dying.
  """

  @behaviour Hob.Native

  require Logger

  alias Hob.Element.RefusedError
  alias Hob.Event.Tag
  alias Hob.Native.Backend
  alias Hob.Native.Controls
  alias Hob.Native.Environment

  @default_size {800, 600}

  @impl Hob.Native
  def open(window_id, options, frame, notify) when notify == self() do
    :ok = Environment.put()

    window = %{
      id: window_id,
      title: options.title,
      size: Tuple.to_list(options.size || @default_size),
      min_size: options.min_size && Tuple.to_list(options.min_size),
      resizable: options.resizable,
      chrome: options.chrome,
      lifecycle: [:close_request],
      commands: [],
      release_focus: true,
      root: %{tree: frame.tree}
    }

    with :ok <- window |> Backend.window_process_open() |> name_controls(frame.tree),
         do: warn_of_menus(window_id, frame.menus)
  end

  @impl Hob.Native
  def keep(window_id), do: Backend.window_process_keep(window_id)

  @impl Hob.Native
  def update(window_id, frame) do
    drawn = Backend.window_process_update(window_id, frame.tree)

    with :ok <- name_controls(drawn, frame.tree),
         do: warn_of_menus(window_id, frame.menus)
  end

  @impl Hob.Native
  def drain(window_id) do
    with {:ok, events} <- Backend.window_process_drain(window_id),
         do: {:ok, Enum.flat_map(events, &event/1)}
  end

  @impl Hob.Native
  def focus(window_id), do: Backend.window_process_focus(window_id)

  @impl Hob.Native
  def follow_focus(pid) do
    with :ok <- Backend.window_process_follow_focus(pid) do
      if Hob.Inspector.Server.enabled?(),
        do: Logger.warning("[hob] the inspector can't see the windows of Hob.Windows yet")

      :ok
    end
  end

  @impl Hob.Native
  def close(window_id) do
    with {:ok, waiting} <- Backend.window_process_close(window_id) do
      if waiting > 0,
        do: Logger.debug("[hob] window #{window_id} closed with #{waiting} events waiting")

      :ok
    end
  end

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

  # The native side has one shape for its events, the maps `Hob.Runtime` takes. This is the only
  # place that knows both.
  defp event(%{type: :click, event: name} = click) do
    [{:click, Tag.decode(name), Map.get(click, :value, %{modifiers: []})}]
  end

  defp event(%{type: :change, event: name} = change),
    do: [{:change, Tag.decode(name), change[:value]}]

  defp event(%{type: :window_close_request}), do: [{:window, :close_request}]

  # A tree that asks for another is refused (`Hob.Window.Tree`), so none should come.
  defp event(%{type: type}) do
    warn_once(type, "a native event #{inspect(type)} has no place in Hob.Native; left out")
    []
  end

  defp warn_of_menus(window_id, menus) do
    # On a Mac hob's own app menu is always there.
    if Enum.drop(menus, if(match?({:unix, :darwin}, :os.type()), do: 1, else: 0)) != [],
      do: warn_once(:menus, "window #{window_id} has menus, which can't be shown yet")

    :ok
  end

  # Once for each window: this runs in its process.
  defp warn_once(what, message) do
    if Process.put({__MODULE__, what}, true) == nil, do: Logger.warning("[hob] " <> message)
  end
end

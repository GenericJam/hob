defmodule Hob.Native.GPUI do
  @moduledoc """
  The windows of `Hob.Windows` on the screen, drawn by GPUI: `Hob.Native` for real.

      children = [{Hob.Windows, native: Hob.Native.GPUI, name: MyApp.Windows, app_name: "Notes"}]

  A window's `c:Hob.Window.render/1` returns what `~HOB` makes, with `on_click={tag}` and
  `on_change={tag}` (`Hob.Event.Tag`). GPUI starts with the first window that opens. It is one per
  VM, and `Hob.Display.Native` uses the same: started beside the windows, without a window of its
  own, that sets the app's theme, fonts, name and icon for these windows too.

  `HOB_HEADLESS=1` works as `Hob.Display.Native.headless?/0` says.

  ## What these windows don't have yet

  What asks for one of these fails to render, and the log says which it was, or a warning says so
  once. No control looks alive and does nothing.

  ### Events

  A window hears of clicks, changes and the request to close. A tree that asks for another event,
  with `phx-submit` or `phx-scroll` for example, fails to render. So does one with a control that
  would need one: `Hob.UI.tree/1`, a dropdown menu with an item to choose, a drop target or
  something to drag, a list or table that loads as it scrolls, a column that sorts, a link in rich
  text, a button that copies, pastes or picks a file, and a multi-line input whose Enter submits.

  ### Pictures

  Images by `Hob.ResourceRef`, and with them streams. A tree with one fails to render;
  `Hob.Raster` works. The UI scale of `Hob.Display.Native` is for its own windows only.

  ### Menus and dialogs

  What `c:Hob.Window.menus/1` returns is checked, but not shown, and its shortcuts do nothing. A
  warning says so once, when a window first has some. There are no file dialogs, and no
  announcements to screen readers.

  ### Word of the window

  A window isn't told that the system went dark, or that it was minimized or moved.

  ### Tools

  `Hob.Inspector` and `mix hob.inspect` see these windows, and drive them. They have no menus, no file
  dialogs and no UI scale to work with.

  ### Quitting

  Nobody is told that the last window has closed. A window whose process hangs without dying can't
  be closed.
  """

  @behaviour Hob.Native

  require Logger

  alias Hob.Native.Backend
  alias Hob.Native.Environment
  alias Hob.Native.GPUI.Events
  alias Hob.Native.GPUI.Gaps
  alias Hob.Native.Tools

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

    with :ok <- Backend.window_process_open(window),
         do: Gaps.warn_of_menus(window_id, frame.menus)
  end

  @impl Hob.Native
  def keep(window_id), do: Backend.window_process_keep(window_id)

  @impl Hob.Native
  def update(window_id, frame) do
    with :ok <- Backend.window_process_update(window_id, frame.tree),
         do: Gaps.warn_of_menus(window_id, frame.menus)
  end

  @impl Hob.Native
  def drain(window_id) do
    with {:ok, events} <- Backend.window_process_drain(window_id),
         do: {:ok, Events.from_native(events)}
  end

  @impl Hob.Native
  def focus(window_id), do: Backend.window_process_focus(window_id)

  @impl Hob.Native
  def follow_focus(pid), do: Backend.window_process_follow_focus(pid)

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
  def tool(_window_id, :environment, [:ui_scale]), do: {:ok, %{ui_scale: 1.0, system: false}}

  def tool(_window_id, :environment, [{:ui_scale, _scale}]),
    do: {:error, "the windows of Hob.Native.GPUI have no UI scale yet"}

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
  The native runtime of an open window, for the functions of `Hob.Native.Backend` that look at
  one, as `inspect_layout/2` and `capture_window/3`. For tests and tools.
  """
  @spec runtime(Hob.Native.window_id()) :: {:ok, reference()} | {:error, :unknown_window}
  def runtime(window_id), do: Backend.window_process_runtime(window_id)
end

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

  A window hears of clicks, shortcuts, changes, the request to close, and how it is: dark mode, its
  state and its place. A tree that asks for another event,
  with `phx-submit` or `phx-scroll` for example, fails to render. So does one with a control that
  would need one: `Hob.UI.tree/1`, a dropdown menu with an item to choose, a drop target or
  something to drag, a list or table that loads as it scrolls, a column that sorts, a link in rich
  text, a button that copies, pastes or picks a file, and a multi-line input whose Enter submits.

  ### Pictures

  Images by `Hob.ResourceRef`, and with them streams. A tree with one fails to render;
  `Hob.Raster` works. The UI scale of `Hob.Display.Native` is for its own windows only.

  ### Menus and dialogs

  The icons of menu items. A warning says so once. A dialog for files can't show only some types of
  file.

  ### Tools

  `Hob.Inspector` sees none of these windows. With `HOB_INSPECT=1` a warning says so.

  ### Quitting

  The system isn't held back when the session ends, so `:system` is never said: on macOS and Windows
  the app is ended at once, on Linux it stops in order without asking the windows. Nobody is told that
  the last window has closed. A window whose process hangs without dying can't
  be closed.
  """

  @behaviour Hob.Native

  require Logger

  alias Hob.Native.Backend
  alias Hob.Native.Environment
  alias Hob.Native.GPUI.Events
  alias Hob.Native.GPUI.Gaps
  alias Hob.Native.GPUI.Menus
  alias Hob.Native.GPUI.Paths
  alias Hob.Native.GPUI.Places
  alias Hob.Native.GPUI.Shortcuts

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
      lifecycle: [:close_request, :appearance, :state],
      commands: Shortcuts.to_payload(frame),
      release_focus: true,
      root: %{tree: frame.tree}
    }

    with :ok <- Backend.window_process_open(window, place, Menus.to_payload(frame.menus)),
         do: Gaps.warn_of_icons(window_id, frame.menus)
  end

  @impl Hob.Native
  def displays, do: Backend.window_process_displays()

  @impl Hob.Native
  def keep(window_id), do: Backend.window_process_keep(window_id)

  @impl Hob.Native
  def update(window_id, frame) do
    menus = Menus.to_payload(frame.menus)
    shortcuts = Shortcuts.to_payload(frame)

    with :ok <- Backend.window_process_update(window_id, frame.tree, shortcuts, menus),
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
  def announce(window_id, text, politeness),
    do: Backend.window_process_announce(window_id, text, politeness == :assertive)

  @impl Hob.Native
  def quit_answer(answer), do: Backend.window_process_quit_answer(answer == :yes)

  @impl Hob.Native
  def follow_focus(pid) do
    with :ok <- Backend.window_process_follow_focus(pid), do: Gaps.warn_of_inspector()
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
end

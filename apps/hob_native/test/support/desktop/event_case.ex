defmodule Hob.TestSupport.Desktop.Live do
  @moduledoc """
  A window made of two functions: `:view` renders its assigns, and `:handle` makes new ones of an
  event and them. Every event goes to `:test` too, before it is handled, but for what a window is told of
  itself.
  """
  use Hob.Window

  @impl Hob.Window
  def render(assigns), do: assigns.view.(assigns)

  @impl Hob.Window
  def handle_info(message, socket) when elem(message, 0) == :window, do: {:noreply, socket}

  def handle_info(event, socket) do
    send(socket.assigns.test, {:told, event})
    {:noreply, Hob.Socket.assign(socket, socket.assigns.handle.(event, socket.assigns))}
  end
end

defmodule Hob.TestSupport.Desktop.EventCase do
  @moduledoc "Presses real keys and buttons on a `Hob.TestSupport.Desktop.Live`, through X11."

  import ExUnit.Assertions
  import Hob.TestSupport.Desktop.WindowCase

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Live
  alias Hob.Windows

  @doc """
  Opens a window named `:live` that has the focus and is drawn. `state` are assigns; `handle` gives
  those an event changes. Without X11, what it returns is only good for `drag_files/5`.
  """
  def live(windows, state, view, handle \\ fn _event, _assigns -> %{} end) do
    args = Map.merge(%{view: view, handle: handle}, state)
    {:ok, id, _pid} = open(windows, :live, Live, args)
    x11? = match?({:unix, :linux}, :os.type())
    window = if x11?, do: Linux.window_id!("live")
    {:ok, runtime} = GPUI.runtime(id)
    # Only the frames after this say where things are, and the new size makes one.
    {:ok, _layout} = Backend.inspect_layout(runtime, id)

    if x11? do
      Linux.resize!(window, 420, 320)
      Linux.move_window!(window, 0, 0)
    end

    :ok = Windows.focus(windows, :live)
    assert eventually(fn -> focused(windows) == [:live] end)
    drawn(windows, id)
    %{windows: windows, id: id, window: window}
  end

  @doc "Waits until what the window has made of its events is on the screen."
  def drawn(windows, id) do
    %{} = assigns(windows, :live)
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 30_000)
    :ok
  end

  @doc "Clicks `count` times at a point of an element: from its top left, or its middle."
  def click(live, element_id, at \\ :middle, count \\ 1) do
    drawn(live.windows, live.id)
    {x, y} = point(live, element_id, at)
    Linux.repeat_click!(live.window, x, y, count)
  end

  @doc "Turns the wheel over an element, down for a negative `dy`."
  def wheel(live, element_id, dy) do
    {x, y} = point(live, element_id, :middle)
    Linux.scroll!(live.window, x, y, 0, dy)
  end

  @doc "What the system sends while files are dragged over the window, at a point of it."
  def drag_files(live, kind, x, y, paths) do
    {:ok, runtime} = GPUI.runtime(live.id)
    numbers = [x, y, 0.0, 0.0, 0.0]
    {:ok, _ok} = Backend.inject_input(runtime, live.id, [kind, "", "" | paths], numbers, [])
    drawn(live.windows, live.id)
  end

  @doc "Presses keys by their X11 names, once what came before is on the screen."
  def keys(live, keys) do
    drawn(live.windows, live.id)
    Linux.press_fast!(List.wrap(keys), 20)
  end

  @doc "A point of an element in the window, in whole points."
  def point(live, element_id, at) do
    place = element(live.id, element_id)

    {x, y} =
      case at do
        :middle -> {place.width / 2, place.height / 2}
        {x, y} -> {x, y}
      end

    {round(place.x + x), round(place.y + y)}
  end
end

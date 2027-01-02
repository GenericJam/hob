defmodule Hob.TestSupport.Desktop.Told do
  @moduledoc """
  Sends every message it gets to `:test`, but for the state and place each window is told, and
  stays open while `:stay` is true.
  """
  use Hob.Window

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div id="all" class="flex w-full h-full bg-white" on_click={assigns.tag}>
      <text>Click</text>
    </div>
    """
  end

  @impl Hob.Window
  def handle_info({:window, _what, _value}, socket), do: {:noreply, socket}

  def handle_info(message, socket) do
    send(socket.assigns.test, {:told, self(), message})
    {:noreply, socket}
  end

  @impl Hob.Window
  def handle_close(socket) do
    send(socket.assigns.test, {:asked_to_close, self()})
    {if(socket.assigns.stay, do: :stay, else: :close), socket}
  end
end

defmodule Hob.TestSupport.Desktop.Shows do
  @moduledoc "Shows `:tree`, and sends every message it gets to `:test`."
  use Hob.Window

  @impl Hob.Window
  def render(assigns), do: assigns.tree

  @impl Hob.Window
  def handle_info(message, socket) do
    send(socket.assigns.test, {:told, self(), message})
    {:noreply, socket}
  end
end

defmodule Hob.TestSupport.Desktop.WindowCase do
  @moduledoc """
  An E2E test of the windows of `Hob.Windows`. It gets `:windows`, one that shows them with
  `Hob.Native.GPUI`, and the helpers here.
  """
  use ExUnit.CaseTemplate

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.OwnVM
  alias Hob.Windows

  @x11_names %{
    "down" => "Down",
    "end" => "End",
    "home" => "Home",
    "pagedown" => "Page_Down",
    "tab" => "Tab"
  }

  using do
    quote do
      import Hob.TestSupport.Desktop.WindowCase

      @moduletag :e2e
      @moduletag :capture_log
      @moduletag timeout: 180_000
    end
  end

  setup do
    %{windows: start_supervised!({Windows, native: GPUI})}
  end

  @doc "The tag of a test that types, clicks or looks through X11."
  @spec x11() :: keyword()
  def x11, do: [skip: not match?({:unix, :linux}, :os.type()) && "goes through X11"]

  @doc "The tag of a test that reads what a screen reader would (`OwnVM.screen_reader!/1`)."
  @spec screen_reader() :: keyword()
  def screen_reader, do: [skip: is_nil(OwnVM.registry()) && "needs at-spi2-core"]

  @doc "Opens a window with the title `name`. Its `:test` is the calling process."
  def open(windows, name, module, args) do
    args = Map.put(args, :test, self())
    Windows.open(windows, name, module, args, title: "#{name}", size: {400, 300})
  end

  @doc "The assigns of a window, once it has handled what it was sent."
  def assigns(windows, name),
    do: Enum.find(Windows.list(windows, timeout: 30_000), &(&1.name == name)).assigns

  @doc "The names of the windows that have the focus: one or none."
  def focused(windows), do: for(%{focused: true, name: name} <- Windows.list(windows), do: name)

  @doc "An element on the screen, by its ID: its place, and what it shows."
  def element(window_id, id) do
    {:ok, runtime} = GPUI.runtime(window_id)

    look = fn ->
      {:ok, layout} = Backend.inspect_layout(runtime, window_id)
      Enum.find(layout.elements, &(&1.id == id))
    end

    # The first question only makes the frames after it say where things are, and an idle window
    # draws none. The clock, which runs already, has it draw one.
    look.()
    {:ok, _status} = Backend.clock(runtime, "resume", 0, "initial")

    assert eventually(fn -> look.() != nil end)
    look.()
  end

  @doc "Waits until the newest frame the window was given is on the screen. Returns its runtime."
  def await_drawn(window_id) do
    {:ok, runtime} = GPUI.runtime(window_id)
    {:ok, _window_id} = Backend.await_frame(runtime, window_id, 5_000)
    runtime
  end

  @doc "The pixels of a point on the display of an app's first window: 2 on most Macs."
  @spec pixels_per_point(GenServer.server()) :: number()
  def pixels_per_point(app), do: hd(Hob.Inspector.windows(app)).scale

  @doc "The red, green and blue at a point of a window, in points."
  def pixel(window_id, {x, y}) do
    runtime = await_drawn(window_id)
    {:ok, %{png: png}} = Backend.capture_window(runtime, window_id, [x, y, 1.0, 1.0])
    {:ok, _width, _height, <<red, green, blue, _rest::binary>>} = Backend.decode_image(png)
    {red, green, blue}
  end

  @doc "Clicks at a point of a window, in points, with the keys `modifiers` held."
  def click_at(window_id, x, y, modifiers) do
    runtime = await_drawn(window_id)

    for kind <- ["down", "up"] do
      numbers = [x, y, 0.0, 0.0, 1.0]
      button = [kind, "left", ""]
      {:ok, _ok} = Backend.inject_input(runtime, window_id, button, numbers, modifiers)
    end

    :ok
  end

  @doc """
  Presses keys, by the names shortcuts have. With X11 as a keyboard does, in the window that has the
  focus; elsewhere the window gets what the system sends for a key.
  """
  @spec press_keys(pos_integer(), [String.t()]) :: :ok
  def press_keys(window_id, keys) do
    if match?({:unix, :linux}, :os.type()) do
      Linux.press_fast!(Enum.map(keys, &Map.get(@x11_names, &1, &1)), 20)
    else
      runtime = await_drawn(window_id)
      numbers = List.duplicate(0.0, 5)

      for key <- keys, kind <- ["key_down", "key_up"] do
        {:ok, _ok} = Backend.inject_input(runtime, window_id, [kind, "", key], numbers, [])
      end
    end

    await_drawn(window_id)
    :ok
  end

  @doc "Ends a simulated appearance after the test. The windows, and their runtimes, are gone by then."
  def follow_system_at_exit do
    ExUnit.Callbacks.on_exit(fn ->
      {:ok, runtime} = Backend.start_runtime()
      {:ok, {_appearance, false, _drawn}} = Backend.appearance(runtime, "system")
      Backend.stop_runtime(runtime)
    end)
  end

  @doc "Whether no window on the screen has this title."
  def gone?(title), do: Linux.window_presence!(nil, title).window == :missing

  @doc "Waits for what the window system tells nobody. Returns whether it came."
  def eventually(condition, tries \\ 200) do
    cond do
      condition.() -> true
      tries == 0 -> false
      true -> Process.sleep(25) && eventually(condition, tries - 1)
    end
  end
end

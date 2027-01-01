defmodule Hob.Windows.ThemeE2ETest do
  # Light and dark in real windows, read from their pixels. The system's own setting is simulated.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  defmodule Page do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="page" class="flex flex-col w-full h-full">
        <div id="muted" class="w-20 h-10 bg-muted" />
        <div id="half" class="w-20 h-10 bg-primary/50" />
        <div id="card" class="w-20 h-10 bg-card" />
        <div id="fixed" class="w-20 h-10 bg-[#336699]" />
        <div id="lit" class="w-20 h-10 bg-muted hover:bg-destructive" />
        <div id="framed" class="w-20 h-10 border-4 border-ring" />
        <div
          id="both"
          class="w-20 h-6 bg-[#aa0000] hover:bg-[#bb0000] dark:bg-[#0000aa] dark:hover:bg-[#0000bb]"
        />
        <Hob.UI.progress id="component" label="Done" value={100} max={100} />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(message, socket) do
      send(socket.assigns.test, {:told, self(), message})
      {:noreply, socket}
    end
  end

  defmodule Drawn do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="page" class="flex flex-col w-full h-full text-foreground">
        <div id="code" class="w-full h-24">
          <Hob.UI.code_viewer id="viewer" label="Code" mode="diff" class="w-full h-full">
            <Hob.UI.code_line id="one" number={1} text="Ada" kind="addition" />
          </Hob.UI.code_viewer>
        </div>
        <scroll id="list" class="w-full h-24" scrollbar="always">
          <div :for={n <- 1..40} id={"row-#{n}"} class="h-6"><text>Row</text></div>
        </scroll>
      </div>
      """
    end
  end

  defmodule Surfaces do
    @moduledoc false
    use Hob.Window

    import Hob.Menu, only: [item: 3, submenu: 2]

    @impl Hob.Window
    def menus(_assigns) do
      [
        {"File",
         [
           item("Open", :open, key: "primary-o"),
           item("Off", :off, disabled: true),
           submenu("More", [item("Deep", :deep, [])])
         ]}
      ]
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="page" class="flex flex-col w-full h-full">
        <img raster={Hob.ResourceRef.new("nobody", :raster)} class="w-20 h-10" />
        <Hob.UI.virtual_list id="off" label="Off" disabled={true} class="h-20 w-full">
          <Hob.UI.virtual_list_item :for={n <- 1..3} id={"row-#{n}"}>
            <text>Row {n}</text>
          </Hob.UI.virtual_list_item>
        </Hob.UI.virtual_list>
      </div>
      """
    end
  end

  # What the middle of each element shows. `page` is the window's own background.
  @light %{
    page: 0xFFFFFF,
    muted: 0xF5F5F5,
    half: 0x8B8B8B,
    card: 0xFFFFFF,
    fixed: 0x336699,
    lit: 0xF5F5F5,
    both: 0xAA0000
  }
  @dark %{
    page: 0x0A0A0A,
    muted: 0x262626,
    half: 0x828282,
    card: 0x0A0A0A,
    fixed: 0x336699,
    lit: 0x262626,
    both: 0x0000AA
  }

  test "every window turns dark with the system, without a word from its process", %{
    windows: windows
  } do
    {first, pid} = page(windows, :first, :light)
    {second, _pid} = page(windows, :second, :light)
    assert_shows(first, @light)

    # A process that can't draw: the change is the native side's.
    :sys.suspend(pid)
    system(first, :dark)
    assert_shows(first, @dark)
    assert_shows(second, @dark)
    assert Windows.appearance(windows) == %{chosen: :system, drawn: :dark}
    :sys.resume(pid)
    assert_receive {:told, ^pid, {:window, :appearance, :dark}}, 5_000

    system(first, :light)
    assert_shows(first, @light)
    assert_shows(second, @light)
    assert_receive {:told, ^pid, {:window, :appearance, :light}}, 5_000
  end

  test "a border, a colour under the pointer and a component change too", %{windows: windows} do
    {id, _pid} = page(windows, :first, :light)
    border = {:framed, :left}
    bar = {:component, :bottom}
    assert_shows(id, %{border => 0x737373, bar => 0x171717})

    point_at(id, "lit")
    assert_shows(id, %{lit: 0xDC2626})
    system(id, :dark)
    assert_shows(id, %{:lit => 0xF87171, border => 0x737373, bar => 0xF5F5F5})

    point_at(id, "both")
    assert_shows(id, %{both: 0x0000BB})
    system(id, :light)
    assert_shows(id, %{both: 0xBB0000})
  end

  test "code and a scroll bar change too", %{windows: windows} do
    :ok = Windows.set_appearance(windows, :light)
    {:ok, id, _pid} = open(windows, :drawn, Drawn, %{})

    for {mode, paper, ink} <- [{:light, 1, 0}, {:dark, 0, 1}, {:light, 1, 0}] do
      :ok = Windows.set_appearance(windows, mode)
      # Nearly all is paper, with a line in green on it, and the bar at the right edge.
      assert eventually(fn -> round(common(id, "code", :all)) == paper end, 80)
      assert Enum.any?(lights(id, "code", :all), &(abs(&1 - ink) < 0.3))
      assert round(common(id, "list", :all)) == paper
      assert Enum.any?(lights(id, "list", :right), &(abs(&1 - paper) > 0.1))
    end
  end

  @tag x11()
  test "the menu bar, an open menu, a disabled list and a stream without a frame keep nothing of the light",
       %{windows: windows} do
    :ok = Windows.set_appearance(windows, :light)
    light = with_menu(windows, :turned)
    :ok = Windows.set_appearance(windows, :dark)
    {:ok, _ok} = Backend.clock(await_drawn(light.id), "finish", 0, "hide")
    turned = pixels(light.id)
    assert turned != light.pixels
    :ok = Windows.close(windows, :turned)

    assert with_menu(windows, :opened).pixels == turned
    # Not a light pixel but those of letters and lines.
    assert Enum.count(turned, &(&1 > 0.5)) < length(turned) / 50
  end

  test "a fixed app stays as it is when the system changes, and nobody is told", %{
    windows: windows
  } do
    {id, pid} = page(windows, :first, :light)
    :ok = Windows.set_appearance(windows, :dark)
    assert_shows(id, @dark)
    assert_receive {:told, ^pid, {:window, :appearance, :dark}}, 5_000

    runtime = system(id, :dark)
    {:ok, {"light", true, "dark"}} = Backend.appearance(runtime, "light")
    assert_shows(id, @dark)
    refute_receive {:told, ^pid, {:window, :appearance, _any}}, 300

    :ok = Windows.set_appearance(windows, :system)
    assert_shows(id, @light)
    assert_receive {:told, ^pid, {:window, :appearance, :light}}, 5_000
    assert Windows.appearance(windows) == %{chosen: :system, drawn: :light}
  end

  test "the app's own colours are drawn in each mode, and a later window has them" do
    windows =
      own(
        appearance: :light,
        theme_colors: %{light: %{card: 0x0F766E, muted: 0x123456}, dark: %{background: 0x101820}}
      )

    {first, _pid} = page(windows, :first, nil)
    assert_shows(first, %{@light | card: 0x0F766E, muted: 0x123456, lit: 0x123456})

    :ok = Windows.set_appearance(windows, :dark)
    {second, _pid} = page(windows, :second, nil)

    for id <- [first, second],
        do: assert_shows(id, %{page: 0x101820, card: 0x101820, muted: 0x262626})
  end

  test "a window whose process dies stays dark, and the next one is told", %{windows: windows} do
    {id, pid} = page(windows, :first, :light)
    :ok = Windows.set_appearance(windows, :dark)
    assert_receive {:told, ^pid, {:window, :appearance, :dark}}, 5_000

    Process.exit(pid, :kill)
    assert_receive {:told, next, {:window, :appearance, :dark}} when next != pid, 5_000
    assert_shows(id, @dark)
  end

  test "the colours Elixir names are those on the screen", %{windows: windows} do
    page(windows, :first, nil)

    for given <- [
          nil,
          %{dark: %{background: 0x101820, foreground: 0xABCDEF, border: 0x123123}},
          %{dark: %{secondary: 0x334455, secondary_foreground: 0xFEDCBA, primary: 0x2DD4BF}},
          %{dark: %{destructive: 0xFF0000, accent: 0x445566, accent_foreground: 2, popover: 1}},
          %{light: %{card_foreground: 0x112233, muted: 0x223344}}
        ],
        mode <- [:light, :dark] do
      {:ok, colors} = Hob.Theme.parse(given)
      :ok = GPUI.set_theme(mode, colors)
      assert {:ok, {name, drawn}} = Backend.app_theme_drawn()
      assert name == "#{mode}"

      assert Map.new(drawn, fn {name, rgba} -> {String.to_existing_atom(name), rgba} end) ==
               Hob.Theme.palette(mode, colors)
    end
  end

  test "the inspector says a colour's name and what it is now", %{windows: windows} do
    {id, _pid} = page(windows, :first, :light)
    :ok = Windows.set_appearance(windows, :dark)
    assert_shows(id, @dark)

    assert %{colors: %{background: "primary/50 #fafafa80"}} = inspected(windows, "half")
    assert %{"hover" => %{background: "#0000bb"}} = inspected(windows, "both").states
    lit = inspected(windows, "lit")
    assert %{"hover" => %{background: "destructive #f87171"}} = lit.states
  end

  # A window whose first menu is open.
  defp with_menu(windows, name) do
    {:ok, id, _pid} = open(windows, name, Surfaces, %{})
    runtime = await_drawn(id)
    :ok = Windows.focus(windows, name)
    assert eventually(fn -> focused(windows) == [name] end)
    closed = pixels(id)
    Linux.press_fast!(["alt+f"], 100)
    {:ok, _ok} = Backend.clock(runtime, "finish", 0, "hide")
    assert eventually(fn -> pixels(id) != closed end)
    Process.sleep(300)
    %{id: id, pixels: pixels(id)}
  end

  defp pixels(id) do
    {:ok, %{png: png}} = Backend.capture_window(await_drawn(id), id, [0.0, 0.0, 400.0, 300.0])
    {:ok, _width, _height, pixels} = Backend.decode_image(png)
    for <<red, green, blue, _alpha <- pixels>>, do: (red + green + blue) / 765
  end

  # How light each pixel of an element is, from 0 to 1: of `:all`, or its `:right` edge.
  defp lights(id, name, part) do
    runtime = await_drawn(id)
    place = element(id, name)
    left = if part == :right, do: place.x + place.width - 10, else: place.x
    region = [left, place.y, place.x + place.width - left, place.height]
    {:ok, %{png: png}} = Backend.capture_window(runtime, id, region)
    {:ok, _width, _height, pixels} = Backend.decode_image(png)
    for <<red, green, blue, _alpha <- pixels>>, do: (red + green + blue) / 765
  end

  defp common(id, name, part) do
    {light, _count} = id |> lights(name, part) |> Enum.frequencies() |> Enum.max_by(&elem(&1, 1))
    light
  end

  defp inspected(windows, id) do
    [element] = Hob.Inspector.find(windows, %{test_id: id})
    element
  end

  defp own(opts) do
    stop_supervised!(Windows)
    start_supervised!({Windows, [native: GPUI] ++ opts})
  end

  # An open window, once the system is as the test wants it.
  defp page(windows, name, system) do
    {:ok, id, pid} = open(windows, name, Page, %{})
    await_drawn(id)
    follow_system_at_exit()
    if system, do: system(id, system)
    assert_receive {:told, ^pid, {:window, :place, _place}}, 5_000
    forget(pid)
    {id, pid}
  end

  # As if the system's setting had changed.
  defp system(id, mode) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _now} = Backend.appearance(runtime, "#{mode}")
    runtime
  end

  defp forget(pid) do
    receive do
      {:told, ^pid, {:window, _what, _value}} -> forget(pid)
    after
      100 -> :ok
    end
  end

  defp assert_shows(id, expected) do
    points = Map.new(expected, fn {at, _color} -> {at, at(id, at)} end)
    look = fn -> Map.new(points, fn {at, point} -> {at, color(pixel(id, point))} end) end
    eventually(fn -> close?(look.(), expected) end, 80)
    shown = look.()
    assert close?(shown, expected), "shown #{inspect(shown, base: :hex)}"
  end

  # A blended colour may be one off.
  defp close?(shown, expected) do
    Enum.all?(expected, fn {at, color} ->
      <<r, g, b>> = <<shown[at]::24>>
      <<red, green, blue>> = <<color::24>>
      abs(r - red) <= 1 and abs(g - green) <= 1 and abs(b - blue) <= 1
    end)
  end

  defp color({red, green, blue}), do: red * 0x10000 + green * 0x100 + blue

  defp at(_id, :page), do: {350, 280}
  defp at(id, name) when is_atom(name), do: at(id, {name, :middle})

  defp at(id, {name, where}) do
    place = element(id, "#{name}")
    middle = {place.x + place.width / 2, place.y + place.height / 2}

    case where do
      :middle -> middle
      # Its place is that inside the border, which is 4 wide.
      :left -> {place.x - 2, elem(middle, 1)}
      # A progress bar is under its label.
      :bottom -> {place.x + 40, place.y + place.height - 4}
    end
  end

  defp point_at(id, name) do
    {x, y} = at(id, {name, :middle})
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _ok} = Backend.inject_input(runtime, id, ["move", "", ""], [x, y, 0.0, 0.0, 0.0], [])
  end
end

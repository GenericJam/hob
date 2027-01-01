defmodule Hob.Windows.ScaleE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Inspector
  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Shows
  alias Hob.Text
  alias Hob.UI
  alias Hob.Windows

  setup do
    on_exit(fn -> Backend.text_scale("simulate", 0.0) end)
  end

  test "every window is drawn larger, now open or later, and is told", %{windows: windows} do
    :ok = Windows.set_ui_scale(windows, 1)
    {:ok, one, pid} = open(windows, :one, Shows, %{tree: box()})
    assert %{width: 100.0, height: 50.0} = element(one, "box")
    assert content(one) == {400.0, 300.0}

    :ok = Windows.set_ui_scale(windows, 1.5)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.5}}, 5_000
    assert eventually(fn -> match?(%{width: 150.0, height: 75.0}, element(one, "box")) end)

    {:ok, two, _pid} = open(windows, :two, Shows, %{tree: box()})
    assert %{width: 150.0, height: 75.0} = element(two, "box")
    assert content(two) == {600.0, 450.0}
  end

  test "a picture without a size grows too", %{windows: windows} do
    :ok = Windows.set_ui_scale(windows, 2)
    {:ok, red} = Hob.Picture.new(Hob.Raster.new(50, 50, :binary.copy(<<255, 0, 0, 255>>, 2_500)))
    assigns = %{red: red}

    tree = ~HOB"""
    <div class="flex items-start w-full h-full bg-white"><img raster={assigns.red} /></div>
    """

    {:ok, id, _pid} = open(windows, :picture, Shows, %{tree: tree})
    assert pixel(id, {95.0, 95.0}) == {255, 0, 0}
    assert pixel(id, {105.0, 105.0}) == {255, 255, 255}
  end

  test "the windows follow the system's text size until the app sets a number",
       %{windows: windows} do
    {:ok, id, pid} = open(windows, :system, Shows, %{tree: box()})
    {:ok, _setting} = Backend.text_scale("simulate", 1.25)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.25}}, 5_000
    assert eventually(fn -> element(id, "box").width == 125.0 end)

    :ok = Windows.set_ui_scale(windows, 1)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.0}}, 5_000
    {:ok, _setting} = Backend.text_scale("simulate", 2.0)
    refute_receive {:told, ^pid, {:window, :ui_scale, _scale}}, 300

    :ok = Windows.set_ui_scale(windows, :system)
    assert_receive {:told, ^pid, {:window, :ui_scale, 2.0}}, 5_000
  end

  # On the screen each is twice as far from the corner, and twice as large.
  @tag x11()
  test "places and sizes in events are those of the template", %{windows: windows} do
    :ok = Windows.set_ui_scale(windows, 2)
    live = live(windows, %{buffer: nil}, &places/1)

    assert hear({:bounds, :room}) == %{x: 10.0, y: 10.0, width: 100.0, height: 20.0}
    assert %{x: 20.0, y: 20.0, width: 200.0, height: 40.0} = element(live.id, "room")

    assert %{viewport_height: 30.0, max_offset_y: 270.0, content_height: 300.0} =
             hear({:scroll, :pages})

    wheel(live, "pages", -4_000)
    assert_receive {:told, {:scroll, :pages, %{offset_y: 270.0}}}, 30_000

    {x, y} = point(live, "room", {20, 10})
    Linux.drag!(live.window, x, y, x + 60, y + 10)
    assert %{phase: :down, width: 100.0, height: 20.0} = down = hear({:pointer, :room})
    assert {round(down.x), round(down.y)} == {10, 5}
    assert_receive {:told, {:pointer, :room, %{phase: :up} = up}}, 30_000
    assert {round(up.x), round(up.y)} == {40, 10}

    drag_files(live, "file_enter", 30.0, 180.0, ["/a"])
    drag_files(live, "file_move", 40.0, 184.0, [])
    assert_receive {:told, {:drag_over, :zone, %{x: 20.0, y: 92.0}}}, 30_000
    drag_files(live, "file_drop", 40.0, 184.0, [])
    assert %{x: 20.0, y: 92.0, paths: ["/a"]} = hear({:drop, :zone})
  end

  @tag x11()
  test "so are those in a text, and the rows a list asks for", %{windows: windows} do
    view = fn assigns ->
      Process.get(:buffer) || Process.put(:buffer, elem(Text.Buffer.new("one\ntwo"), 1))
      range = Text.Range.new(Text.Position.new(0, 0), Text.Position.new(0, 3))
      assigns = Map.merge(assigns, %{buffer: Process.get(:buffer), ranges: [range]})

      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white">
        <UI.virtual_list id="list" label="Rows" total_count={1_000} item_height={20} on_range={:load} class="flex-none h-[60px]"></UI.virtual_list>
        <text_surface id="text" class="flex-none w-full h-[60px]" buffer={@buffer} geometry_ranges={@ranges} on_geometry={:geometry} />
      </div>
      """
    end

    at = fn scale, name ->
      :ok = Windows.set_ui_scale(windows, scale)
      {:ok, id, _pid} = open(windows, name, Hob.TestSupport.Desktop.Live, live_args(view))
      :ok = drawn_by(id)
      assert_receive {:told, {:geometry, :geometry, %{ranges: [%{rectangles: [place]}]}}}, 30_000
      told = {place, hear({:range, :load})}
      :ok = Windows.close(windows, name)
      told
    end

    {place, range} = at.(1, :one)
    {larger, larger_range} = at.(2, :two)
    assert larger_range == range

    # Glyphs are placed on whole pixels, so a text twice as large isn't exactly twice as wide.
    for side <- [:x, :y, :width, :height],
        do: assert_in_delta(Map.fetch!(larger, side), Map.fetch!(place, side), 1.5)
  end

  test "a process that takes a window over draws it at the scale it has by then",
       %{windows: windows} do
    {:ok, id, pid} = open(windows, :crash, Shows, %{tree: box()})
    :ok = Windows.set_ui_scale(windows, 1.5)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.5}}, 5_000
    monitor = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}, 5_000
    :ok = Windows.set_ui_scale(windows, 2)

    assert eventually(fn -> Windows.whereis(windows, :crash) not in [nil, pid] end)
    assert eventually(fn -> match?(%{width: 200.0, height: 100.0}, element(id, "box")) end)
  end

  test "the tools read the scale and set it", %{windows: windows} do
    {:ok, id, pid} = open(windows, :tools, Shows, %{tree: box()})
    assert %{system: true} = Inspector.ui_scale(windows)
    assert %{ui_scale: 1.5, system: false} = Inspector.ui_scale(windows, 1.5)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.5}}, 5_000
    assert %{width: 150.0} = element(id, "box")

    assert %{note: _it_changes_nothing} = Inspector.text_scale(windows, 1.25)
    assert %{system: true} = Inspector.ui_scale(windows, :system)
    assert_receive {:told, ^pid, {:window, :ui_scale, 1.25}}, 5_000
    assert %{ui_scale: 2.0, text_scale: 2.0, system: true} = Inspector.text_scale(windows, 2)
    assert %{width: 200.0} = element(id, "box")
  end

  test "a scale no window could be used at is refused, and the system's is brought into bounds",
       %{windows: windows} do
    {:ok, _id, pid} = open(windows, :bounds, Shows, %{tree: box()})
    refused = ~r/a number from 0.25 to 8, or :system/
    assert_raise ArgumentError, refused, fn -> Inspector.ui_scale(windows, 1.0e-50) end
    assert {:error, :invalid_ui_scale} = GPUI.set_ui_scale(1.0e-50)
    assert {:error, :invalid_ui_scale} = GPUI.set_ui_scale(8.1)

    {:ok, _setting} = Backend.text_scale("simulate", 1.0e-50)
    assert_receive {:told, ^pid, {:window, :ui_scale, least}}, 5_000
    assert least == 0.25
  end

  defp places(_assigns) do
    ~HOB"""
    <div class="flex flex-col p-[10px] gap-[10px] w-full h-full bg-white">
      <div id="room" class="flex-none w-[100px] h-[20px]" on_bounds={:room} on_pointer={:room}></div>
      <scroll id="pages" class="flex-none w-[100px] h-[30px]" on_scroll={:pages}>
        <div class="w-full h-[300px]"></div>
      </scroll>
      <UI.drop_target
        id="zone"
        class="flex-none w-[100px] h-[40px]"
        on_drag_enter={:zone}
        on_drag_over={:zone}
        on_drag_leave={:zone}
        on_drop={:zone}
      >
        <text>Drop here</text>
      </UI.drop_target>
    </div>
    """
  end

  defp live_args(view), do: %{view: view, handle: fn _event, _assigns -> %{} end}

  defp drawn_by(id) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 30_000)
    :ok
  end

  # What was told last of it.
  defp hear({kind, tag} = event) do
    assert_receive {:told, {^kind, ^tag, info}}, 30_000
    last(event, info)
  end

  defp last({kind, tag} = event, info) do
    receive do
      {:told, {^kind, ^tag, info}} when kind != :pointer -> last(event, info)
    after
      0 -> info
    end
  end

  defp box do
    ~HOB"""
    <div class="flex w-full h-full bg-white"><div id="box" class="w-[100px] h-[50px]"></div></div>
    """
  end

  defp content(id) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, info} = Backend.inspect_window(runtime, id)
    {info.content_width, info.content_height}
  end
end

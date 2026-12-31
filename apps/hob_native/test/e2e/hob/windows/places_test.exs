defmodule Hob.Windows.PlacesE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.UI

  @tag x11()
  test "the pointer: pressed, dragged out of the element and let go", %{windows: windows} do
    view = fn _assigns ->
      ~HOB"""
      <div class="w-full h-full bg-white">
        <div id="gap" class="ml-[50px] mt-[20px] w-[100px] h-[60px]" on_pointer={{:drag, :left}}></div>
      </div>
      """
    end

    live = live(windows, %{}, view)
    {x, y} = point(live, "gap", {10, 10})
    Linux.drag!(live.window, x, y, x + 200, y + 5)

    assert_receive {:told, {:pointer, {:drag, :left}, down}}, 5_000
    assert %{phase: :down, width: 100.0, height: 60.0} = down
    assert Enum.sort(Map.keys(down)) == [:height, :phase, :width, :x, :y]
    assert {round(down.x), round(down.y)} == {10, 10}
    assert %{phase: :up} = up = last_pointer(down)
    assert {round(up.x), round(up.y)} == {210, 15}
  end

  @tag x11()
  test "where an element is, also when the window changes", %{windows: windows} do
    view = fn _assigns ->
      ~HOB"""
      <div class="p-[10px] w-full h-full bg-white">
        <div id="room" class="w-full h-[50px]" on_bounds={:room}></div>
      </div>
      """
    end

    live = live(windows, %{}, view)
    assert_receive {:told, {:bounds, :room, first}}, 5_000
    assert Enum.sort(Map.keys(first)) == [:height, :width, :x, :y]
    assert %{x: 10.0, y: 10.0, height: 50.0} = first

    Linux.resize!(live.window, 500, 320)
    assert_receive {:told, {:bounds, :room, %{x: 10.0, width: 480.0}}}, 5_000
  end

  @tag x11()
  test "how far a scroll is scrolled", %{windows: windows} do
    view = fn _assigns ->
      ~HOB"""
      <div class="w-full h-full bg-white">
        <scroll id="pages" class="w-full h-[200px]" on_scroll={{:pages, 1}}>
          <div class="w-full h-[1000px]"></div>
        </scroll>
      </div>
      """
    end

    live = live(windows, %{}, view)
    assert_receive {:told, {:scroll, {:pages, 1}, top}}, 5_000

    assert top == %{
             offset_y: 0.0,
             max_offset_y: 800.0,
             viewport_height: 200.0,
             content_height: 1000.0
           }

    wheel(live, "pages", -4_000)
    assert_receive {:told, {:scroll, {:pages, 1}, %{offset_y: 800.0}}}, 5_000
  end

  @tag x11()
  test "keys in a text field, by what they type or their name", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="p-4 w-full h-full bg-white">
        <text_input id="field" value={assigns.text} on_change={:text} on_keydown={:down} on_keyup={:up} />
      </div>
      """
    end

    live =
      live(windows, %{text: ""}, view, fn
        {:change, :text, text}, _assigns -> %{text: text}
        _event, _assigns -> %{}
      end)

    click(live, "field")
    keys(live, ["a", "Escape"])
    assert_receive {:told, {:keydown, :down, %{key: "a"}}}, 5_000
    assert_receive {:told, {:keyup, :up, %{key: "a"}}}, 5_000
    assert_receive {:told, {:keydown, :down, %{key: "escape"}}}, 5_000
    assert assigns(windows, :live).text == "a"
  end

  # Each load takes as long as reading a slow disk. All that was scrolled past meanwhile is one
  # load, not one for each step of the wheel.
  @tag x11()
  test "a list that loads slowly skips what was scrolled past", %{windows: windows} do
    view = fn assigns ->
      items =
        for n <- assigns.range.first..(assigns.range.last - 1)//1,
            do: UI.virtual_list_item(%{id: "row-#{n}", children: [~HOB"<text>{n}</text>"]})

      ~HOB"""
      <div class="w-full h-full bg-white">
        <UI.virtual_list
          id="list"
          label="Rows"
          total_count={100_000}
          offset={assigns.range.first}
          item_height={40}
          on_range={:load}
          class="h-[280px]"
        >
          {items}
        </UI.virtual_list>
      </div>
      """
    end

    live =
      live(windows, %{range: %{first: 0, last: 0}}, view, fn {:range, :load, range}, _assigns ->
        Process.sleep(1_000)
        %{range: range}
      end)

    assert_receive {:told, {:range, :load, %{first: 0}}}, 5_000
    # 30 steps, a tenth of a second apart.
    wheel(live, "list", -1_200)
    %{range: range} = settled(windows)
    assert range.first > 10

    assert loads(0) < 10
  end

  # Until the window has loaded nothing new for a second.
  defp settled(windows, before \\ nil) do
    now = assigns(windows, :live)
    if now.range == before, do: now, else: Process.sleep(1_000) && settled(windows, now.range)
  end

  defp loads(count) do
    receive do
      {:told, {:range, :load, _range}} -> loads(count + 1)
    after
      0 -> count
    end
  end

  defp last_pointer(%{phase: :up} = info), do: info

  defp last_pointer(%{phase: _down_or_move}) do
    assert_receive {:told, {:pointer, _tag, %{phase: phase} = next}}, 5_000
    assert phase in [:move, :up]
    last_pointer(next)
  end
end

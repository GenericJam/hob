defmodule Hob.Windows.PlacesE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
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

    assert_receive {:told, {:pointer, {:drag, :left}, down}}, 30_000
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
    assert_receive {:told, {:bounds, :room, first}}, 30_000
    assert Enum.sort(Map.keys(first)) == [:height, :width, :x, :y]
    assert %{x: 10.0, y: 10.0, height: 50.0} = first

    Linux.resize!(live.window, 500, 320)
    assert_receive {:told, {:bounds, :room, %{x: 10.0, width: 480.0}}}, 30_000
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
    assert_receive {:told, {:scroll, {:pages, 1}, top}}, 30_000

    assert top == %{
             offset_y: 0.0,
             max_offset_y: 800.0,
             viewport_height: 200.0,
             content_height: 1000.0
           }

    wheel(live, "pages", -4_000)
    assert_receive {:told, {:scroll, {:pages, 1}, %{offset_y: 800.0}}}, 30_000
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
    assert_receive {:told, {:keydown, :down, %{key: "a"}}}, 30_000
    assert_receive {:told, {:keyup, :up, %{key: "a"}}}, 30_000
    assert_receive {:told, {:keydown, :down, %{key: "escape"}}}, 30_000
    assert assigns(windows, :live).text == "a"
  end

  # The first load after a turn of the wheel takes as long as the test wants. All that was scrolled
  # past meanwhile is one load, not one for each step.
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

    test = self()

    live =
      live(windows, %{range: %{first: 0, last: 0}, slow: true}, view, fn
        {:range, :load, %{first: 0} = range}, _assigns ->
          %{range: range}

        {:range, :load, range}, %{slow: true} ->
          send(test, {:loading, self()})

          receive do
            :loaded -> %{range: range, slow: false}
          end

        {:range, :load, range}, _assigns ->
          %{range: range}
      end)

    assert_receive {:told, {:range, :load, %{first: 0}}}, 30_000
    # 30 steps.
    wheel(live, "list", -1_200)
    assert_receive {:loading, window}, 30_000
    {:ok, runtime} = GPUI.runtime(live.id)
    {:ok, _window_id} = Backend.await_frame(runtime, live.id, 30_000)
    told = told(0)
    send(window, :loaded)
    drawn(windows, live.id)
    assert %{range: %{first: first}} = assigns(windows, :live)
    assert first > 10
    assert told(0) + told < 8
  end

  defp told(count) do
    receive do
      {:told, {:range, :load, _range}} -> told(count + 1)
    after
      0 -> count
    end
  end

  defp last_pointer(%{phase: :up} = info), do: info

  defp last_pointer(%{phase: _down_or_move}) do
    assert_receive {:told, {:pointer, _tag, %{phase: phase} = next}}, 30_000
    assert phase in [:move, :up]
    last_pointer(next)
  end
end

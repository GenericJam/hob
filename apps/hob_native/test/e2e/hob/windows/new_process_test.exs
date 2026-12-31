defmodule Hob.Windows.NewProcessE2ETest do
  # What a process hears of a window that another one had, and of a list that asks for something
  # else.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Text
  alias Hob.UI
  alias Hob.Windows

  @tag x11()
  test "after a crash the rows are asked for and the places told again", %{windows: windows} do
    view = fn assigns ->
      # The buffer is the process's own.
      Process.get(:buffer) || Process.put(:buffer, buffer())

      assigns =
        Map.merge(assigns, %{
          buffer: Process.get(:buffer),
          rows: rows("row", assigns.rows, &UI.virtual_list_item/1),
          items: rows("item", %{first: 0, last: 50}, &UI.virtual_item/1),
          ranges: [Text.Range.new(Text.Position.new(0, 0), Text.Position.new(0, 3))]
        })

      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white">
        <div id="room" class="flex-none w-full h-[20px]" on_bounds={:room}></div>
        <scroll id="pages" class="w-full h-[40px]" on_scroll={:pages}>
          <div class="w-full h-[500px]"></div>
        </scroll>
        <UI.virtual_list id="list" label="Rows" total_count={1_000} offset={assigns.rows_from} item_height={20} on_range={:load} class="h-[80px]">
          {assigns.rows}
        </UI.virtual_list>
        <UI.virtual_collection id="items" label="Items" on_range={:items} class="h-[60px]">
          {assigns.items}
        </UI.virtual_collection>
        <text_surface
          id="text"
          class="w-full h-[60px]"
          buffer={assigns.buffer}
          focus_request={1}
          geometry_ranges={assigns.ranges}
          on_viewport={:viewport}
          on_caret={:caret}
          on_geometry={:geometry}
        />
      </div>
      """
    end

    handle = fn
      {:range, :load, range}, _assigns -> %{rows: range, rows_from: range.first}
      _event, _assigns -> %{}
    end

    live = live(windows, %{rows: %{first: 0, last: 0}, rows_from: 0}, view, handle)

    told = [
      range: :load,
      range: :items,
      bounds: :room,
      scroll: :pages,
      viewport: :viewport,
      caret: :caret,
      geometry: :geometry
    ]

    first = Map.new(told, &{&1, hear(&1)})
    drawn(windows, live.id)
    # The window got its size after it was first drawn.
    before = Map.new(first, fn {event, info} -> {event, last(event, info)} end)

    pid = Windows.whereis(windows, :live)
    monitor = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}, 30_000

    for event <- told, do: assert({event, hear(event)} == {event, before[event]})
    assert eventually(fn -> assigns(windows, :live).rows == before[{:range, :load}] end)
    assert before[{:range, :load}].last > 3
  end

  @tag x11()
  test "a list whose tag changes asks for the rows of the new one", %{windows: windows} do
    view = fn assigns ->
      assigns = Map.put(assigns, :items, rows("row", assigns.rows, &UI.virtual_list_item/1))

      ~HOB"""
      <div class="w-full h-full bg-white">
        <button id="next" class="w-[100px] h-[40px]" on_click={:next}><text>Next</text></button>
        <UI.virtual_list id="list" label="Rows" total_count={1_000} item_height={20} on_range={{:load, assigns.folder}} class="h-[80px]">
          {assigns.items}
        </UI.virtual_list>
      </div>
      """
    end

    none = %{first: 0, last: 0}

    handle = fn
      {:click, :next, _info}, _assigns -> %{folder: "b", rows: none}
      {:range, {:load, folder}, range}, %{folder: folder} -> %{rows: range}
      _late, _assigns -> %{}
    end

    live = live(windows, %{folder: "a", rows: none}, view, handle)
    range = hear({:range, {:load, "a"}})
    click(live, "next")
    assert hear({:range, {:load, "b"}}) == range
    assert eventually(fn -> assigns(windows, :live).rows == range end)
  end

  defp rows(name, %{first: first, last: last}, item) do
    for n <- first..(last - 1)//1,
        do: item.(%{id: "#{name}-#{n}", children: [~HOB"<text>{n}</text>"]})
  end

  defp buffer do
    {:ok, buffer} = Text.Buffer.new("one\ntwo\nthree")
    buffer
  end

  defp hear({kind, tag}) do
    assert_receive {:told, {^kind, ^tag, info}}, 30_000
    info
  end

  # What was told last, `info` if nothing came after it.
  defp last({kind, tag} = event, info) do
    receive do
      {:told, {^kind, ^tag, info}} -> last(event, info)
    after
      0 -> info
    end
  end
end

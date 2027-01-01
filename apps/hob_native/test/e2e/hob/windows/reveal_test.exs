defmodule Hob.Windows.RevealE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Inspector

  defmodule Asks do
    @moduledoc "Shows `:view`, and gives the focus to the element it is told of."
    use Hob.Window

    @impl Hob.Window
    def render(assigns), do: assigns.view.(assigns)

    @impl Hob.Window
    def handle_info({:focus, id}, socket), do: {:noreply, Hob.Socket.focus(socket, id)}
    def handle_info(_event, socket), do: {:noreply, socket}
  end

  # A list in a list, each with more than it can show: the inner one begins out of view.
  defp lists(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full bg-white text-black">
      <text id="note">{Map.get(assigns, :note, "")}</text>
      <scroll id="outer" class="flex flex-col w-full h-[200px]">
        <div id="before" class="shrink-0 w-full h-[400px]"></div>
        <div id="inner" class="flex flex-col shrink-0 w-[300px] h-[120px] overflow-y-auto">
          <button :for={n <- 0..9} id={"row-#{n}"} on_click={{:row, n}} class="shrink-0 w-full h-[40px]">Row {n}</button>
        </div>
        <div id="after" class="shrink-0 w-full h-[300px]"></div>
      </scroll>
    </div>
    """
  end

  defp in_view?(live, id) do
    row = element(live.id, id)

    Enum.all?(["outer", "inner"], fn list ->
      list = element(live.id, list)
      row.y >= list.y - 0.5 and row.y + row.height <= list.y + list.height + 0.5
    end)
  end

  @tag x11()
  test "Tab shows what it reaches, and neither the wheel nor a new frame is answered", %{
    windows: windows
  } do
    again = fn event, _assigns -> if event == :again, do: %{note: "again"}, else: %{} end
    live = live(windows, %{note: ""}, &lists/1, again)
    refute in_view?(live, "row-0")

    for n <- 0..9 do
      keys(live, "Tab")
      assert eventually(fn -> in_view?(live, "row-#{n}") end), "row #{n} is out of view"
    end

    keys(live, "ISO_Left_Tab")
    assert eventually(fn -> in_view?(live, "row-8") end)

    wheel(live, "outer", 300)
    assert eventually(fn -> not in_view?(live, "row-8") end)
    away = element(live.id, "row-8").y

    send(Hob.Windows.whereis(windows, :live), :again)
    assert_receive {:told, :again}, 5_000
    drawn(windows, live.id)
    assert element(live.id, "row-8").y == away
  end

  test "an app that gives an element the focus shows it", %{windows: windows} do
    {:ok, id, pid} = open(windows, :asks, Asks, %{view: &lists/1})
    refute in_view?(%{id: id}, "row-6")
    send(pid, {:focus, "row-6"})
    assert eventually(fn -> in_view?(%{id: id}, "row-6") end)
  end

  test "the inspector scrolls the outer list to the inner one, and that to the row", %{
    windows: windows
  } do
    {:ok, id, _pid} =
      open(windows, :live, Hob.TestSupport.Desktop.Live, %{
        view: &lists/1,
        handle: fn _event, _assigns -> %{} end
      })

    _place = element(id, "outer")
    Inspector.click(windows, "row-8")
    assert_receive {:told, {:click, {:row, 8}, _info}}, 5_000
  end
end

defmodule Hob.Test.Native.RevealTest do
  use Hob.Test, native: [size: {320, 240}]

  # An outer list 100 points high: 300 points of nothing, an inner list 80 points high with ten
  # buttons of 30, and 200 points of nothing. `:outer` and `:inner` say how each scrolls.
  defmodule ListsView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      assigns = Map.merge(%{kind: :scroll, height: 30, note: ""}, assigns)

      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <text>{assigns.note}</text>
        {list(assigns.kind, "outer", "w-[300px] h-[100px]", [
          space("before", 300),
          list(assigns.kind, "inner", "w-[200px] h-[80px] shrink-0", Enum.map(0..9, &row(&1, assigns.height))),
          space("after", 200)
        ])}
      </div>
      """
    end

    defp list(:scroll, id, class, children) do
      assigns = %{id: id, class: "flex flex-col " <> class, children: children}
      ~HOB|<scroll id={@id} class={@class}>{@children}</scroll>|
    end

    defp list(:div, id, class, children) do
      assigns = %{id: id, class: "flex flex-col overflow-y-auto " <> class, children: children}
      ~HOB|<div id={@id} class={@class}>{@children}</div>|
    end

    defp list(:hidden, id, class, children) do
      assigns = %{id: id, class: "flex flex-col overflow-hidden " <> class, children: children}
      ~HOB|<div id={@id} class={@class}>{@children}</div>|
    end

    defp space(id, height) do
      assigns = %{id: id, class: "shrink-0 w-full h-[#{height}px]"}
      ~HOB|<div id={@id} class={@class}></div>|
    end

    defp row(n, height) do
      assigns = %{id: "row-#{n}", n: n, class: "shrink-0 w-full h-[#{height}px]"}
      ~HOB|<button id={@id} phx-click={"row-#{@n}"} class={@class}>Row {@n}</button>|
    end
  end

  defmodule StripView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div id="strip" class="flex overflow-x-auto w-[200px] h-[40px]">
        {for n <- 0..9 do
          assigns = Map.put(assigns, :n, n)
          ~HOB(<button id={"tab-#{@n}"} phx-click={"tab-#{@n}"} class="shrink-0 w-[60px] h-[30px]">Tab</button>)
        end}
      </div>
      """
    end
  end

  defp show(ui, assigns \\ []) do
    render(ui, ListsView, assigns)
    settle(ui)
  end

  # Whether all of an element is inside of both lists.
  defp in_view?(ui, id) do
    Enum.all?(["outer", "inner"], fn list ->
      {element, view} = {bounds(ui, id), bounds(ui, list)}

      element.y >= view.y - 0.5 and
        element.y + element.height <= view.y + view.height + 0.5
    end)
  end

  for kind <- [:scroll, :div] do
    test "Tab brings what it reaches into view in every list around it: #{kind}", %{ui: ui} do
      show(ui, kind: unquote(kind))
      refute in_view?(ui, "row-0")

      for n <- 0..9 do
        press(ui, :tab)
        assert in_view?(ui, "row-#{n}"), "row #{n} got the focus out of view"
      end

      press(ui, "shift-tab")
      at = bounds(ui, "row-8")
      assert in_view?(ui, "row-8")

      # It was in view already, and the shortest way is none.
      press(ui, :tab)
      press(ui, "shift-tab")
      assert bounds(ui, "row-8") == at

      for n <- 7..0//-1 do
        press(ui, "shift-tab")
        assert in_view?(ui, "row-#{n}"), "row #{n} got the focus out of view"
      end
    end

    test "a click scrolls there first, as a person does: #{kind}", %{ui: ui} do
      show(ui, kind: unquote(kind))
      click(ui, "row-7")
      assert_receive {:hob, ^ui, {:event, %{type: :click, event: "row-7"}}}
      assert in_view?(ui, "row-7")
    end

    test "nobody is pulled back to the focus: #{kind}", %{ui: ui} do
      show(ui, kind: unquote(kind))
      press(ui, :tab)
      assert in_view?(ui, "row-0")

      scroll(ui, "outer", delta: {0, 500})
      away = bounds(ui, "row-0")
      refute in_view?(ui, "row-0")

      show(ui, kind: unquote(kind), note: "drawn again")
      assert bounds(ui, "row-0").y == away.y
      refute in_view?(ui, "row-0")
    end
  end

  test "a click on what is in view in part doesn't move it", %{ui: ui} do
    show(ui)
    click(ui, "row-9")
    # Of row 7 the lower 20 points are in view: the last 80 of 300 are.
    row = bounds(ui, "row-7")
    refute in_view?(ui, "row-7")

    click(ui, {row.x + 20, row.y + 25})
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "row-7"}}}
    settle(ui)
    assert bounds(ui, "row-7") == row
  end

  test "an element larger than its list shows its start, and stays there", %{ui: ui} do
    show(ui, height: 200)
    press(ui, :tab)
    press(ui, :tab)
    at = bounds(ui, "row-1")
    assert_in_delta at.y, bounds(ui, "inner").y, 0.5

    settle(ui)
    assert bounds(ui, "row-1") == at
  end

  test "a strip moves sideways", %{ui: ui} do
    render(ui, StripView, %{})
    settle(ui)
    strip = bounds(ui, "strip")
    for _tab <- 0..9, do: press(ui, :tab)

    last = bounds(ui, "tab-9")
    assert last.x >= strip.x and last.x + last.width <= strip.x + strip.width + 0.5

    click(ui, "tab-0")
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "tab-0"}}}
    assert_in_delta bounds(ui, "tab-0").x, strip.x, 0.5
  end

  test "a click on what nothing can bring into view says so", %{ui: ui} do
    show(ui, kind: :hidden)

    assert_raise Hob.Test.NativeError, ~r/click failed for "row-7": it isn't in view/, fn ->
      click(ui, "row-7")
    end

    refute_received {:hob, ^ui, {:event, %{type: :click}}}
  end
end

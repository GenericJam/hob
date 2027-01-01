defmodule Hob.Test.Native.SidewaysScrollbarTest do
  # What is wider than its view has a scrollbar at the bottom, as what is taller has one at the side.
  use Hob.Test, native: [size: {320, 240}]

  defmodule Board do
    @moduledoc false
    # A view of 200 by 100. Without a height the content is as high as there is room.
    use Hob.View

    @impl Hob.View
    def render(%{bar: nil} = assigns),
      do: ~HOB|<div class={["flex w-[200px] h-[100px]", @class]}>{content(assigns)}</div>|

    def render(assigns) do
      ~HOB"""
      <scroll
        class={["flex w-[200px] h-[100px]", @class]}
        scrollbar={@bar}
        scroll_request={@request}
        scroll_to={@to}
        phx-scroll="scrolled"
      >
        {content(assigns)}
      </scroll>
      """
    end

    defp content(assigns),
      do:
        ~HOB|<div id="content" class={["relative shrink-0 w-[#{@width}px]", @height && "h-[#{@height}px]"]}>
      <button id="far" phx-click="far" class="absolute left-[300px] top-[200px] w-[20px] h-[20px]" />
    </div>|
  end

  test "it is there while the content is wider, and takes room then", %{ui: ui} do
    show(ui, width: 390)
    assert %{height: 90.0} = bounds(ui, "content")

    show(ui, width: 200)
    assert %{height: 100.0} = bounds(ui, "content")
    drag(ui, {20, 95}, {120, 95})
    assert at(ui) == {0.0, 0.0}
  end

  test "its thumb can be dragged, and a press beside it pages", %{ui: ui} do
    show(ui, width: 390)
    # 200 of 390 show, and 190 are left. The thumb has 200 * (1 - 200 / 390) to go.
    travel = 200 * (1 - 200 / 390)
    drag(ui, {20, 95}, {20 + travel / 2, 95})
    assert_in_delta elem(at(ui), 0), -95, 0.5
    drag(ui, {20 + travel / 2, 95}, {400, 95})
    assert at(ui) == {-190.0, 0.0}

    press_at(ui, {2, 95})
    assert at(ui) == {-30.0, 0.0}
    press_at(ui, {198, 95})
    assert at(ui) == {-190.0, 0.0}

    # Above the bar there is nothing to drag.
    drag(ui, {100, 50}, {0, 50})
    assert at(ui) == {-190.0, 0.0}
  end

  for {name, bar, {right, bottom}} <- [
        {"beside", nil, {190.0, 90.0}},
        {"over", "always", {200.0, 100.0}}
      ] do
    test "both bars #{name} the content leave each other the corner, and hide no end", %{ui: ui} do
      show(ui, class: "overflow-auto", bar: unquote(bar), width: 390, height: 280)
      drag(ui, {20, 94}, {400, 94})
      assert at(ui) == {unquote(right) - 390, 0.0}
      drag(ui, {194, 20}, {194, 400})
      assert at(ui) == {unquote(right) - 390, unquote(bottom) - 280}

      # Back by the last point of each thumb. In the corner there is none.
      drag(ui, {196, 96}, {0, 0})
      assert at(ui) == {unquote(right) - 390, unquote(bottom) - 280}
      drag(ui, {175, 94}, {0, 94})
      drag(ui, {194, 75}, {194, 0})
      assert at(ui) == {0.0, 0.0}
    end
  end

  test "only the bar that is needed takes room", %{ui: ui} do
    show(ui, class: "overflow-auto", width: 100, height: 280)
    drag(ui, {195, 20}, {195, 400})
    # To the very bottom: nothing is kept free there.
    assert {_x, -180.0} = at(ui)
  end

  test "the app hears of the room that the bar at the bottom leaves", %{ui: ui} do
    show(ui, class: "overflow-auto", bar: true, width: 390, height: 280)
    drag(ui, {195, 10}, {195, 400})
    # Reports are held back a moment.
    advance(ui, 1_000)

    assert %{viewport_height: 90.0, content_height: 280.0, max_offset_y: 190.0, offset_y: 190.0} =
             last_scrolled(ui)
  end

  test "a page by key is one of what the bar at the bottom leaves", %{ui: ui} do
    show(ui, class: "overflow-auto", width: 390, height: 280)
    for key <- ["tab", "home", "pagedown"], do: press(ui, key)
    assert_in_delta elem(at(ui), 1), -0.875 * 90, 0.5
  end

  test "scrolled to an element it shows all of it, beside both bars", %{ui: ui} do
    both = [class: "overflow-auto", bar: true, width: 390, height: 280]
    show(ui, both)
    show(ui, both ++ [request: 1, to: "far"])
    settle(ui)
    assert %{x: 170.0, y: 70.0} = bounds(ui, "far")
  end

  test "what shows its end still does when the bar at the bottom comes", %{ui: ui} do
    down = [class: "overflow-auto", bar: true, height: 280]
    show(ui, down ++ [width: 100])
    show(ui, down ++ [width: 100, request: 1, to: "bottom"])
    assert {_x, -180.0} = at(ui)
    show(ui, down ++ [width: 390, request: 1, to: "bottom"])
    assert {_x, -190.0} = at(ui)
  end

  test "what shows its right end still does when the bar at the side comes", %{ui: ui} do
    wide = [class: "overflow-auto", width: 390]
    show(ui, wide ++ [height: 50])
    drag(ui, {20, 95}, {400, 95})
    assert {-190.0, _y} = at(ui)
    show(ui, wide ++ [height: 280])
    assert {-200.0, _y} = at(ui)
  end

  test "what shows its ends still does when the bars begin to take room", %{ui: ui} do
    for bar <- [false, "always"] do
      big = [class: "overflow-auto", width: 390, height: 280]
      show(ui, big ++ [bar: bar])
      focus(ui, "far")
      for key <- ["end" | List.duplicate("right", 5)], do: press(ui, key)
      assert at(ui) == {-190.0, -180.0}
      show(ui, big ++ [bar: true])
      assert at(ui) == {-200.0, -190.0}
    end
  end

  test "an element asked for before there were any bars is beside them", %{ui: ui} do
    small = [class: "overflow-auto", bar: true, width: 100, height: 50]
    show(ui, small)
    show(ui, Keyword.merge(small, width: 390, height: 280, request: 1, to: "far"))
    settle(ui)
    assert %{x: 170.0, y: 70.0} = bounds(ui, "far")
  end

  test "what Tab reaches is beside both bars", %{ui: ui} do
    show(ui, class: "overflow-auto", width: 390, height: 280)
    press(ui, "tab")
    settle(ui)
    assert %{x: 170.0, y: 70.0} = bounds(ui, "far")
  end

  test "it can be left out", %{ui: ui} do
    show(ui, class: "overflow-x-auto", bar: false, width: 390)
    assert %{height: 100.0} = bounds(ui, "content")
  end

  defp show(ui, assigns) do
    render(
      ui,
      Board,
      Keyword.merge(
        [class: "overflow-x-auto", bar: nil, height: nil, request: 0, to: nil],
        assigns
      )
    )

    settle(ui)
  end

  defp last_scrolled(ui, last \\ nil) do
    receive do
      {:hob, ^ui, {:event, %{type: :scroll, value: value}}} -> last_scrolled(ui, value)
    after
      300 -> last
    end
  end

  defp press_at(ui, point) do
    click(ui, point)
    settle(ui)
  end

  defp at(ui) do
    settle(ui)
    %{x: x, y: y} = bounds(ui, "content")
    {x, y}
  end
end

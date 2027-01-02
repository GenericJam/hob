defmodule Hob.Test.Native.ScrollBorderTest do
  # What scrolls inside a border shows its content to the end: the border isn't over it.
  use Hob.Test, native: [size: {320, 240}]

  defmodule Framed do
    @moduledoc false
    # 100 by 100 with a border of 3: 94 by 94 are left for the content.
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <scroll
        id="view"
        class={["flex flex-col w-[100px] h-[100px] border-[3px] border-[#ff0000]", @class]}
        scrollbar={@bar}
        scroll_request={@request}
        scroll_to={@to}
        phx-scroll="scrolled"
      >
        <div :if={@size} id="content" class={"relative shrink-0 w-[#{elem(@size, 0)}px] h-[#{elem(@size, 1)}px]"}>
          <button id="last" phx-click="last" class="absolute right-0 bottom-0 p-0 w-[20px] h-[10px] border-[2px]" />
        </div>
        <div :if={@aside} id="aside" class={["w-[20px] h-[20px]", @aside]} />
        <div :for={page <- @pages} id={page} class="shrink-0 w-full h-full" />
      </scroll>
      """
    end
  end

  # Where "last", 20 by 10, is when it ends where the inside does.
  @at_the_end {77.0, 87.0}

  for {name, class, left} <- [
        {"a border", "", {0, 0}},
        {"a border and padding", "p-[5px]", {5, 5}},
        {"a border that is wider below", "border-b-[9px]", {0, 6}}
      ] do
    test "the wheel goes to the end of the content in #{name}", %{ui: ui} do
      show(ui, class: unquote(class))
      for delta <- [{-1_000, 0}, {0, -1_000}], do: scroll(ui, "view", delta: delta)
      {x, y} = @at_the_end
      {right, bottom} = unquote(Macro.escape(left))
      assert last(ui) == {x - right, y - bottom}
    end
  end

  test "so do the keys and scroll_to", %{ui: ui} do
    show(ui, size: {94, 300})
    for key <- ["tab", "home", "end"], do: press(ui, key)
    assert last(ui) == @at_the_end
    for key <- ["home", "pagedown"], do: press(ui, key)
    # A page is an eighth less than what shows.
    assert_in_delta elem(last(ui), 1), 3 + 290 - 0.875 * 94, 0.5

    show(ui, size: {94, 300}, to: "last", request: 1)
    assert last(ui) == @at_the_end
  end

  test "the thumb goes from end to end inside the border", %{ui: ui} do
    show(ui, size: {80, 300}, bar: "always")
    # It leaves 6 free at each end, and is as long as the part of the content that shows.
    way = (94 - 2 * 6) * (1 - 94 / 300)
    drag(ui, {90, 12}, {90, 12 + way / 2})
    assert_in_delta elem(last(ui), 1), 3 + 290 - 206 / 2, 0.5
    drag(ui, {90, 12 + way / 2}, {90, 200})
    assert elem(last(ui), 1) == 87.0
  end

  for border <- ["", "border-transparent"] do
    test "Tab brings it beside both bars, with #{inspect(border)}", %{ui: ui} do
      show(ui, class: unquote(border), bar: true)
      press(ui, "tab")
      assert last(ui) == {67.0, 77.0}
    end
  end

  test "with padding beside the scrollbar too, which goes when all of it fits", %{ui: ui} do
    show(ui, class: "p-[5px]", bar: true, size: {60, 300})
    scroll(ui, "view", delta: {0, -1_000})
    assert last(ui) == {48.0, 82.0}

    show(ui, class: "p-[5px]", bar: true, size: {60, 60})
    settle(ui)
    scroll(ui, "view", delta: {0, -1_000})
    assert last(ui) == {48.0, 58.0}
  end

  for class <- ["hidden", "absolute top-0 left-0", "absolute bottom-0 right-0"],
      bar <- [true, false] do
    test "nothing scrolls for a child that is #{class}, scrollbar #{bar}", %{ui: ui} do
      show(ui, class: "p-[5px]", bar: unquote(bar), size: {60, 60}, aside: unquote(class))
      for delta <- [{-1_000, 0}, {0, -1_000}], do: scroll(ui, "view", delta: delta)
      # Where it is without any scrolling.
      assert last(ui) == {48.0, 58.0}
    end
  end

  test "what is absolute and further down can be scrolled to, without the padding", %{ui: ui} do
    show(ui, class: "p-[5px]", size: {60, 60}, aside: "absolute top-[200px]")
    scroll(ui, "view", delta: {0, -1_000})
    settle(ui)
    assert %{y: 77.0, height: 20.0} = bounds(ui, "aside")
  end

  test "pages as large as the view all count", %{ui: ui} do
    show(ui, size: nil, pages: ["one", "two", "three"])
    scroll(ui, "view", delta: {0, -1_000})
    settle(ui)
    assert %{y: 3.0, height: 94.0} = bounds(ui, "three")
  end

  test "the app hears how much shows inside the border", %{ui: ui} do
    show(ui, size: {94, 300})
    scroll(ui, "view", delta: {0, -1_000})
    advance(ui, 1_000)

    assert %{viewport_height: 94.0, content_height: 300.0, max_offset_y: 206.0, offset_y: 206.0} =
             last_scrolled(ui)
  end

  for {name, class, size} <- [
        {"as large as the inside", "", {94, 94}},
        {"smaller, with padding", "p-[5px]", {60, 60}},
        {"smaller, with padding and no border", "border-0 p-[5px]", {60, 60}},
        {"smaller, in a grid", "grid p-[5px]", {60, 60}},
        {"not there", "p-[5px]", nil}
      ] do
    test "nothing scrolls when the content is #{name}", %{ui: ui} do
      show(ui, class: unquote(class), size: unquote(Macro.escape(size)))
      for delta <- [{-1_000, 0}, {0, -1_000}], do: scroll(ui, "view", delta: delta)
      advance(ui, 1_000)
      assert %{max_offset_y: +0.0, offset_y: +0.0} = last_scrolled(ui)
    end
  end

  defmodule Nested do
    @moduledoc false
    # A view of 100 by 50 at the top of a longer one, with a content that fits.
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <scroll id="outer" class="flex flex-col w-[200px] h-[200px]" scrollbar={false}>
        <scroll id="inner" class="flex flex-col shrink-0 w-[100px] h-[50px]">
          <div id="fits" class="w-full h-[20px]" />
        </scroll>
        <div class="shrink-0 h-[1000px]">{@note}</div>
      </scroll>
      """
    end
  end

  test "one that is scrolled out above the window has nothing more to scroll", %{ui: ui} do
    render(ui, Nested, note: "")
    scroll(ui, "outer", delta: {0, -600})
    settle(ui)
    # With a scrollbar beside it, it would be 90 wide.
    render(ui, Nested, note: "again")
    settle(ui)
    assert %{y: -600.0, width: 100.0} = bounds(ui, "fits")
  end

  defp show(ui, assigns) do
    defaults = [
      class: "",
      bar: false,
      size: {200, 300},
      request: 0,
      to: nil,
      pages: [],
      aside: nil
    ]

    assigns = Keyword.merge(defaults, assigns)
    render(ui, Framed, Keyword.update!(assigns, :class, &("overflow-auto " <> &1)))
    settle(ui)
  end

  defp last(ui) do
    settle(ui)
    %{x: x, y: y} = bounds(ui, "last")
    {x, y}
  end

  defp last_scrolled(ui, last \\ nil) do
    receive do
      {:hob, ^ui, {:event, %{type: :scroll, value: value}}} -> last_scrolled(ui, value)
    after
      300 -> last
    end
  end
end

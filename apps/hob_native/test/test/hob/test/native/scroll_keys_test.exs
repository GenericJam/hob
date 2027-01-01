defmodule Hob.Test.Native.ScrollKeysTest do
  # What scrolls can be scrolled without a mouse, as in a browser.
  use Hob.Test, native: [size: {320, 240}]

  defmodule Page do
    @moduledoc false
    # 20 rows of 30 points in a view of 200, so 400 to scroll. `:with` is what stands before the rows.
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <div class="flex h-[40px] shrink-0">
          <button id="before" phx-click="before" class="w-[50px] h-[30px]">Before</button>
          <button id="after" phx-click="after" class="w-[50px] h-[30px]">After</button>
        </div>
        <div class="h-[200px] overflow-y-auto">
          {part(assigns)}
          <div :for={n <- 1..@rows} id={"row-#{n}"} class="h-[30px] shrink-0"><text>Row {n}</text></div>
        </div>
      </div>
      """
    end

    defp part(%{with: :nothing} = assigns), do: ~HOB|<div id="top" class="h-[0px]" />|

    defp part(%{with: :button} = assigns),
      do: ~HOB|<UI.button id="top" label="Press" phx-click="pressed" disabled={@disabled} />|

    defp part(%{with: :field} = assigns),
      do: ~HOB|<UI.input id="top" label="Name" value={@value} phx-change="name" />|

    defp part(%{with: :list} = assigns) do
      ~HOB"""
      <UI.virtual_list id="top" label="List" item_height={30} selected="item-1" phx-change="chosen" class="h-[90px]">
        <UI.virtual_list_item :for={n <- 1..10} id={"item-#{n}"}><div id={"in-#{n}"} class="h-[30px]" /></UI.virtual_list_item>
      </UI.virtual_list>
      """
    end
  end

  defp show(ui, assigns \\ []) do
    defaults = [with: :nothing, rows: 20, disabled: false, value: "ab"]
    render(ui, Page, Keyword.merge(defaults, assigns))
    settle(ui)
    Process.put(:top, bounds(ui, "row-1").y)
  end

  # How far the page is scrolled.
  defp scrolled(ui), do: Process.get(:top) - bounds(ui, "row-1").y

  defp keys(ui, keys) do
    for key <- List.wrap(keys), do: press(ui, key)
    settle(ui)
    scrolled(ui)
  end

  test "Tab reaches it, and its keys scroll it", %{ui: ui} do
    show(ui)
    focus(ui, "after")
    assert keys(ui, "down") == 0.0
    assert keys(ui, "tab") == 0.0

    assert keys(ui, "down") == 40.0
    assert keys(ui, "up") == 0.0
    assert keys(ui, "pagedown") == 175.0
    assert keys(ui, "pageup") == 0.0
    assert keys(ui, "space") == 175.0
    assert keys(ui, "shift-space") == 0.0
    assert keys(ui, "end") == 400.0
    assert keys(ui, "down") == 400.0
    assert keys(ui, "home") == 0.0

    # Not with what an app or the system may have a shortcut for.
    assert keys(ui, "ctrl-down") == 0.0
    assert keys(ui, "alt-end") == 0.0
  end

  test "Tab passes one that shows all it has, and stops once it has more", %{ui: ui} do
    show(ui, rows: 3)
    focus(ui, "after")
    press(ui, "tab")
    press(ui, "enter")
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "before"}}}

    show(ui, rows: 20)
    focus(ui, "after")
    assert keys(ui, ["tab", "down"]) == 40.0
  end

  test "with a button in it the button is the stop, and lets through what it doesn't use", %{
    ui: ui
  } do
    show(ui, with: :button)
    focus(ui, "after")
    assert keys(ui, ["tab", "down"]) == 40.0
    assert keys(ui, "space") == 40.0
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "pressed"}}}

    # The next stop is around it again.
    press(ui, "tab")
    press(ui, "enter")
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "before"}}}
  end

  test "a disabled button in it is no stop, so it is one itself", %{ui: ui} do
    show(ui, with: :button, disabled: true)
    focus(ui, "after")
    assert keys(ui, ["tab", "down"]) == 40.0

    show(ui, with: :button)
    focus(ui, "after")
    press(ui, "tab")
    press(ui, "enter")
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "pressed"}}}
  end

  test "a field in it keeps its keys, and lets Page Up and Down through", %{ui: ui} do
    show(ui, with: :field)
    focus(ui, "top")
    assert keys(ui, ["end", "home", "left", "right"]) == 0.0

    press(ui, "end")
    type(ui, " c")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "name", value: "ab "}}}
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "name", value: "ab c"}}}
    assert keys(ui, "space") == 0.0
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "name", value: "ab c "}}}

    assert keys(ui, "pagedown") == 175.0
    assert keys(ui, "pageup") == 0.0
  end

  test "a list in it keeps the arrows", %{ui: ui} do
    show(ui, with: :list)
    focus(ui, "top")
    assert keys(ui, "down") == 0.0
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "chosen"}}}
  end

  test "a click on it gives it the keys", %{ui: ui} do
    show(ui)
    click(ui, "row-2")
    assert keys(ui, "down") == 40.0
  end

  defmodule Nested do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="w-full h-full overflow-y-auto">
        <div id="inner" class="w-[300px] h-[100px] overflow-auto">
          <div :for={n <- 1..@rows} id={"in-#{n}"} class={["h-[30px]", @wide && "w-[500px]"]} />
        </div>
        <div :for={n <- 1..20} id={"out-#{n}"} class="h-[30px]" />
      </div>
      """
    end
  end

  test "one in another: the inner one is the stop, and the outer one goes on at its end", %{
    ui: ui
  } do
    nested(ui)
    at = fn -> {bounds(ui, "in-1").x, bounds(ui, "in-1").y, bounds(ui, "out-1").y} end
    move = fn key -> press(ui, key) && settle(ui) && at.() end

    press(ui, "tab")
    assert move.("right") == {-40.0, 0.0, 100.0}
    # 150 of rows in a view of 100, 10 of which the scrollbar at the bottom takes.
    assert move.("end") == {-40.0, -60.0, 100.0}
    assert move.("down") == {-40.0, -100.0, 60.0}
    assert move.("up") == {-40.0, -60.0, 60.0}
    assert move.("home") == {-40.0, -40.0, 60.0}
    assert move.("home") == {-40.0, 0.0, 100.0}
  end

  test "one that has the focus and no more to scroll leaves the keys to the one around it", %{
    ui: ui
  } do
    nested(ui)
    press(ui, "tab")
    nested(ui, rows: 1, wide: false)
    press(ui, "down")
    settle(ui)
    assert bounds(ui, "out-1").y == 60.0
  end

  test "one that only scrolls sideways leaves the page to the one around it", %{ui: ui} do
    nested(ui, rows: 1)
    for key <- ["tab", "right", "pagedown"], do: press(ui, key)
    settle(ui)
    assert {bounds(ui, "in-1").x, bounds(ui, "out-1").y} == {-40.0, 100.0 - 210.0}
  end

  defp nested(ui, assigns \\ []) do
    render(ui, Nested, Keyword.merge([rows: 5, wide: true], assigns))
    settle(ui)
  end

  defmodule Below do
    @moduledoc false
    # A list far below the edge of a page that scrolls.
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="w-full h-full overflow-y-auto">
        <button id="first" phx-click="first" class="h-[30px]">First</button>
        <div class="h-[600px]" />
        <div id="list" class="h-[100px] overflow-y-auto">
          <div :for={n <- 1..10} id={"line-#{n}"} class="h-[30px]" />
        </div>
      </div>
      """
    end
  end

  test "Tab brings one that is out of sight into view", %{ui: ui} do
    render(ui, Below, [])
    focus(ui, "first")
    settle(ui)
    assert bounds(ui, "line-1").y == 630.0

    press(ui, "tab")
    settle(ui)
    top = bounds(ui, "line-1").y
    assert top >= 0 and top + 100 <= 240

    press(ui, "down")
    settle(ui)
    assert bounds(ui, "line-1").y == top - 40
  end

  test "a screen reader knows that it has the focus", %{ui: ui} do
    show(ui)
    role = if match?({:unix, :darwin}, :os.type()), do: "group", else: "scrollview"
    refute accessible(ui, role: role)[:focused]
    focus(ui, "after")
    press(ui, "tab")
    settle(ui)
    assert %{focused: true} = accessible(ui, role: role)
  end
end

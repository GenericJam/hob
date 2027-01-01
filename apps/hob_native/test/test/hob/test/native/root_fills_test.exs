defmodule Hob.Test.Native.RootFillsTest do
  # The outermost element of a `Hob.Window` has no size here. What is in it scrolls only because it
  # fills the window.
  use Hob.Test, native: [size: {400, 300}]

  defmodule Tasks do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <text>Tasks</text>
        <div id="list" class="flex-1 overflow-y-auto">
          <div :for={n <- 1..@count} id={"row-#{n}"} class="h-[40px]">
            <button :if={@buttons} id={"open-#{n}"} on_click={{:open, n}}>Open {n}</button>
          </div>
        </div>
      </div>
      """
    end
  end

  test "Tab gets to the list, and Page Down scrolls it to its end and no further", %{ui: ui} do
    open_window!(ui, Tasks, %{count: 50, buttons: false})
    %{y: top, height: height} = bounds(ui, "list")
    assert top + height == 284.0
    assert bounds(ui, "row-1").y == top

    press(ui, "tab")
    press(ui, "pagedown")
    settle(ui)
    assert bounds(ui, "row-1").y < top - 100

    press(ui, "end")
    settle(ui)
    last = bounds(ui, "row-50")
    assert_in_delta last.y + last.height, 284, 0.1
  end

  test "Tab to a button below scrolls it into view", %{ui: ui} do
    open_window!(ui, Tasks, %{count: 50, buttons: true})
    %{y: top, height: height} = bounds(ui, "list")
    for _ <- 1..30, do: press(ui, "tab")
    settle(ui)

    %{y: y, height: button} = bounds(ui, "open-29")
    assert y >= top and y + button <= top + height
    assert bounds(ui, "row-1").y < top
  end

  defmodule BelowABar do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="bar" class="h-[24px]">File</div>
      <div id="page" class={["flex flex-col", @class]}>
        <div id="list" class="flex-1 overflow-y-auto">
          <div :for={n <- 1..50} id={"row-#{n}"} class="h-[40px]">{n}</div>
        </div>
        <div id="foot" class="h-[20px]">Foot</div>
      </div>
      <Hob.UI.Overlay.dialog id="ask" title="Sure?" open={@asking} on_change={:asking}>
        <:content><text>All?</text></:content>
      </Hob.UI.Overlay.dialog>
      """
    end

    @impl Hob.Window
    def handle_info({:change, name, value}, socket), do: {:noreply, assign(socket, name, value)}
  end

  test "below another element at the root, one with h-full or flex-1 takes what is left", %{
    ui: ui
  } do
    window = open_window!(ui, BelowABar, %{class: "h-full", asking: false})

    for class <- ["h-full", "flex-1 min-h-0"] do
      send_view(window, {:change, :class, class})
      assert {class, bounds(ui, "bar")} == {class, %{x: 0.0, y: 0.0, width: 400.0, height: 24.0}}

      assert {class, bounds(ui, "page")} ==
               {class, %{x: 0.0, y: 24.0, width: 400.0, height: 276.0}}

      assert bounds(ui, "list").height == 256.0
      assert bounds(ui, "foot").y == 280.0
    end

    # The dialog takes no place among them, closed or open.
    send_view(window, {:change, :asking, true})
    assert bounds(ui, "page").height == 276.0
  end
end

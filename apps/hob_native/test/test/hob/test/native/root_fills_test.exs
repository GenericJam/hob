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
    window = open_window!(ui, Tasks, %{count: 50, buttons: true})
    %{y: top, height: height} = bounds(ui, "list")
    for _ <- 1..30, do: press(ui, "tab")
    settle(ui)

    %{y: y, height: button} = bounds(ui, "open-29")
    assert y >= top and y + button <= top + height
    assert bounds(ui, "row-1").y < top
    assert window
  end
end

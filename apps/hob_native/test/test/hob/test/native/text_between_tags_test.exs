defmodule Hob.Test.Native.TextBetweenTagsTest do
  use Hob.Test, native: [size: {480, 360}]

  defmodule View do
    use Hob.View

    import Hob.UI, only: [button: 1, checkbox: 1]

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class={["flex flex-col items-start gap-2", @indented && "pl-[40px]", nil]}>
        <.button id="between" phx-click="add">Add {@count}</.button>
        <.button id="written" label={"Add #{@count}"} phx-click="add" />
        <.checkbox id={7} phx-change="paid">Invoice {@count}</.checkbox>
        <div id={8} accessibility_role="group" accessibility_label="Eight" phx-click="eight">
          <text>Eight</text>
        </div>
      </div>
      """
    end
  end

  test "is shown, names the control and is clicked, as a label= is", %{ui: ui} do
    render(ui, View, count: 3, indented: false)
    assert %{role: "button", name: "Add 3"} = accessible(ui, "between")
    assert %{role: "checkbox", name: "Invoice 3"} = accessible(ui, name: "Invoice 3")

    # The width is that of the words on it.
    assert bounds(ui, "between").width == bounds(ui, "written").width

    click(ui, "between")
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "add"}}}

    width = bounds(ui, "between").width
    render(ui, View, count: 3_000_000, indented: false)
    assert %{name: "Add 3000000"} = accessible(ui, "between")
    assert bounds(ui, "between").width > width + 20
  end

  test "a class in a list is applied when its condition holds", %{ui: ui} do
    render(ui, View, count: 3, indented: false)
    x = bounds(ui, "between").x
    render(ui, View, count: 3, indented: true)
    assert_in_delta bounds(ui, "between").x, x + 40, 0.01
  end

  test "an id that is an integer is found as an integer and as text", %{ui: ui} do
    render(ui, View, count: 3, indented: false)
    assert bounds(ui, 8) == bounds(ui, "8")
    assert %{name: "Eight"} = node = accessible(ui, 8)
    assert node == accessible(ui, "8")
    assert node == accessible(ui, id: 8)

    click(ui, 8)
    assert_receive {:hob, ^ui, {:event, %{type: :click, event: "eight"}}}
    click(ui, 7)
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "paid", value: true}}}
  end
end

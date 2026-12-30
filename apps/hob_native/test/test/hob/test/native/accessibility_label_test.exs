defmodule Hob.Test.Native.AccessibilityLabelTest do
  use Hob.Test, native: [size: {480, 360}]

  # Two rows of a list, whose controls show the same words.
  defmodule RowsView do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2">
        <UI.button id="delete" label="Delete" accessibility_label={assigns.names.button} phx-click="delete" />
        <UI.checkbox id="paid" label="Paid" accessibility_label={assigns.names.checkbox} checked={false} phx-change="paid" />
        <UI.switch id="remind" label="Remind me" accessibility_label={assigns.names.switch} checked={true} phx-change="remind" />
        <UI.sidebar_item id="open" label="Open" accessibility_label={assigns.names.sidebar_item} phx-click="open" />
      </div>
      """
    end
  end

  @none %{button: nil, checkbox: nil, switch: nil, sidebar_item: nil}

  test "a control is named by its accessibility_label, else by the label it shows", %{ui: ui} do
    shown = """
    - button "Delete" #delete
    - checkbox "Paid"
    - switch "Remind me" #remind [checked]
    - button "Open" #open
    """

    render(ui, RowsView, names: @none)
    assert aria_snapshot(ui) == shown

    render(ui, RowsView,
      names: %{
        button: "Delete invoice 7",
        checkbox: "Invoice 7 is paid",
        switch: "Remind me of invoice 7",
        sidebar_item: "Open invoice 7"
      }
    )

    assert aria_snapshot(ui) == """
           - button "Delete invoice 7" #delete
           - checkbox "Invoice 7 is paid"
           - switch "Remind me of invoice 7" #remind [checked]
           - button "Open invoice 7" #open
           """

    render(ui, RowsView, names: @none)
    assert aria_snapshot(ui) == shown
  end

  test "an empty accessibility_label is refused, because the control would have no name" do
    for control <- [&Hob.UI.button/1, &Hob.UI.sidebar_item/1] do
      assert_raise ArgumentError, ~r/accessibility_label/, fn ->
        control.(%{id: "delete", label: "Delete", accessibility_label: ""})
      end
    end

    for control <- [&Hob.UI.checkbox/1, &Hob.UI.switch/1] do
      assert_raise ArgumentError, ~r/accessibility_label/, fn ->
        control.(%{id: "paid", label: "Paid", accessibility_label: "", "phx-change": "paid"})
      end
    end
  end
end

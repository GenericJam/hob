defmodule Hob.Test.Native.OverlayNodesTest do
  # What screen readers are told of what opens, and of controls with a name around them (#33).
  use Hob.Test, native: [size: {400, 300}]

  alias Hob.UI
  alias Hob.UI.Overlay

  defmodule Overlays do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col">
        <Overlay.popover id="process" label="Runtime process" open={@open == :popover} phx-change="changed">
          <:trigger><text>Inspect</text></:trigger>
          <:content><text>Running</text></:content>
        </Overlay.popover>
        <Overlay.dropdown_menu id="actions" label="Workspace actions" open={@open == :menu} phx-change="changed" phx-select="chosen">
          <:trigger><text>Actions</text></:trigger>
          <:item value="copy">Duplicate</:item>
        </Overlay.dropdown_menu>
        <UI.slider id="volume" label="Volume" value={40} phx-change="changed" />
        <UI.radio_group id="plan" label="Plan" value="free" options={[{"Free", "free"}, {"Team", "team"}]} phx-change="changed" />
      </div>
      """
    end
  end

  test "a popover has its name, and a menu is in no dialog", %{ui: ui} do
    render(ui, Overlays, open: :popover)
    assert aria_snapshot(ui) =~ ~r/- dialog "Runtime process".*:\n +- text: Running/

    render(ui, Overlays, open: :menu)
    assert aria_snapshot(ui) =~ ~s(menuitem "Duplicate")
    refute aria_snapshot(ui) =~ "dialog"
    # The focus is on something that screen readers have.
    assert %{role: "menu"} = accessible(ui, :focused)
  end

  test "a slider is said once, and radios are in a radio group", %{ui: ui} do
    render(ui, Overlays, open: nil)
    snapshot = aria_snapshot(ui)
    assert [_before, _after] = String.split(snapshot, ~s("Volume"))
    assert snapshot =~ ~r/- radiogroup "Plan".*:\n +- radio "Free"/
  end

  defmodule Asks do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <Overlay.dialog id="rename" title={@title} open={true} phx-change="changed">
        <:content><UI.input id="name" label="New name" value="" phx-change="changed" /></:content>
      </Overlay.dialog>
      """
    end
  end

  # A screen reader says what gets the focus. That is the dialog's content.
  test "a dialog's content, which gets the focus, has the dialog's title", %{ui: ui} do
    render(ui, Asks, title: "Rename the note")
    assert %{role: "group", name: "Rename the note"} = accessible(ui, :focused)

    render(ui, Asks, title: "Rename again")
    assert %{role: "group", name: "Rename again"} = accessible(ui, :focused)
  end
end

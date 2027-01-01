defmodule Hob.Test.Native.IconTest do
  use Hob.Test, native: [size: {320, 240}]

  defmodule Icons do
    @moduledoc false
    use Hob.Window

    import Hob.UI, only: [icon: 1]

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <div id="plain" class="flex"><.icon name="trash" /></div>
        <div id="large" class="flex"><.icon name="trash" class="size-6 dark:size-8" /></div>
        <div id="narrow" class="flex w-2"><.icon name="trash" /><div id="after" class="w-1 h-1" /></div>
        <div id="away" class="flex"><.icon name="trash" class="hidden" /></div>
        <div id="row" class="flex w-4" on_click={:row}><.icon name="pencil" /></div>
        <.icon name="check" label="Done" />
        <.icon name={@name} label="Later" />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, tag, _info}, socket), do: {:noreply, assign(socket, :clicked, tag)}
    def handle_info(_other, socket), do: {:noreply, socket}
  end

  test "an icon is 16 points, or what its class says, and gives no room away", %{ui: ui} do
    window = open_window!(ui, Icons, %{name: "star"})

    assert %{height: 16.0} = bounds(ui, "plain")
    assert %{height: 24.0} = bounds(ui, "large")
    assert bounds(ui, "after").x == bounds(ui, "narrow").x + 16
    assert bounds(ui, "away").height == 0

    system_appearance(window, :dark)
    assert %{height: 32.0} = bounds(ui, "large")
  end

  test "screen readers are told of an icon with a label, and of no other", %{ui: ui} do
    open_window!(ui, Icons, %{name: "star"})
    told = aria_snapshot(ui)
    assert length(Regex.scan(~r/- (image|img) /, told)) == 2
    assert told =~ ~s("Done") and told =~ ~s("Later")
  end

  test "a click on an icon is one on what it is in", %{ui: ui} do
    window = open_window!(ui, Icons, %{name: "star"})
    click(ui, "row")
    assert assigns(window).clicked == :row
  end

  @tag :capture_log
  test "a drawing that no icon has is refused", %{ui: ui} do
    forged = %Hob.Icon{name: "x", drawing: "0 0 24 24\npath\td=M0 0\"/><image href=\"a"}
    assert catch_error(open_window!(ui, Icons, %{name: forged}))
  end
end

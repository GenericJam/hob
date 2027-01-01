defmodule Hob.Test.Native.ThemeTest do
  # `dark:` changes more than paint, so what is where changes with the mode, without a new render/1.
  use Hob.Test, native: [size: {320, 240}]

  alias Hob.UI

  defmodule Sized do
    @moduledoc false
    use Hob.Window

    import Hob.UI.Overlay, only: [dialog: 1]

    @impl Hob.Window
    def render(assigns) do
      if assigns[:test], do: send(assigns.test, :rendered)

      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <div id="plain" class="w-10 h-4" />
        <div id="wide" class="w-10 px-4 h-4 dark:w-20 dark:p-0 dark:h-8">
          <div id="inside" class="w-full h-full" />
        </div>
        <div id="night" class="hidden dark:block w-10 h-4" on_click={:night} />
        <UI.button id="save" label="Save" class="w-20 dark:w-40" on_click={:save} />
        <UI.virtual_list id="rows" label="Rows" class="h-20 w-full">
          <UI.virtual_list_item :for={n <- 1..50} id={"item-#{n}"}>
            <div id={"row-#{n}"} class="h-5 dark:h-10"><text>Row {n}</text></div>
          </UI.virtual_list_item>
        </UI.virtual_list>
        <.dialog id="ask" title="Ask" open={Map.get(assigns, :open, false)} on_change={:ask}>
          <:trigger><text>Ask</text></:trigger>
          <:content><div id="in-dialog" class="w-10 h-4 dark:w-20" /></:content>
        </.dialog>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, tag, _info}, socket),
      do: {:noreply, Hob.Socket.assign(socket, :clicked, tag)}

    def handle_info({:window, :appearance, _appearance}, socket), do: {:noreply, socket}
  end

  test "sizes and what is there change with the mode, and back", %{ui: ui} do
    window = open_window!(ui, Sized)

    light = fn ->
      assert %{width: 40.0, height: 16.0} = bounds(ui, "wide")
      assert %{width: 8.0} = bounds(ui, "inside")
      assert bounds(ui, "night").width == 0
      assert %{width: 80.0} = bounds(ui, "save")
      assert %{height: 20.0} = bounds(ui, "row-1")
    end

    light.()
    system_appearance(window, :dark)
    assert %{width: 40.0, height: 16.0} = bounds(ui, "plain")
    assert %{width: 80.0, height: 32.0} = bounds(ui, "wide")
    assert %{width: 80.0} = bounds(ui, "inside")
    assert %{width: 160.0} = bounds(ui, "save")
    assert %{height: 40.0} = bounds(ui, "row-1")

    click(ui, "night")
    assert assigns(window).clicked == :night

    system_appearance(window, :light)
    light.()
  end

  test "an open dialog changes too", %{ui: ui} do
    window = open_window!(ui, Sized, %{open: true})
    assert %{width: 40.0} = bounds(ui, "in-dialog")
    system_appearance(window, :dark)
    assert %{width: 80.0} = bounds(ui, "in-dialog")
  end

  test "the mode needs no new render/1", %{ui: ui} do
    window = open_window!(ui, Sized, %{test: self()})
    bounds(ui, "wide")
    pid = Hob.Windows.whereis(window.windows, :main)
    flush()
    :sys.suspend(pid)
    {:ok, none} = Hob.Theme.parse(nil)
    # As the native side does it in a real window.
    session = :sys.get_state(ui.pid).session
    {:ok, _ok} = Hob.Native.TestDriver.theme(session, true, none.dark.colors, nil)
    {:ok, _x, _y, width, _height} = Hob.Native.TestDriver.bounds(session, "wide")
    assert width == 80.0
    refute_received :rendered
    :sys.resume(pid)
  end

  defp flush do
    receive do
      :rendered -> flush()
    after
      0 -> :ok
    end
  end
end

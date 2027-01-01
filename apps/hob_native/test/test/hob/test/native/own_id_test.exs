defmodule Hob.Test.Native.OwnIdTest do
  # Controls without an id, drawn: what the native side keeps by an id stays with them.
  use Hob.Test, native: [size: {400, 300}]

  defmodule Main do
    @moduledoc false
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col">
        <text :if={@open}>Open</text>
        <UI.button label="Switch" on_click={{:set_open, !@open}} />
        <UI.input label="Name" value={@name} on_change={:name} />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, {:set_open, open}, _info}, socket),
      do: {:noreply, assign(socket, :open, open)}

    def handle_info({:change, :name, name}, socket), do: {:noreply, assign(socket, :name, name)}
    def handle_info(_event, socket), do: {:noreply, socket}
  end

  test "a button whose tag changes keeps the focus, and a field what is typed on", %{ui: ui} do
    window = open_window!(ui, Main, %{open: false, name: ""})
    focus(ui, text: "Switch")

    for open <- [true, false, true] do
      press(ui, :space)
      assert assigns(window).open == open
    end

    focus(ui, text: "Name")
    type(ui, "Ad")
    send_view(window, {:click, {:set_open, false}, %{}})
    type(ui, "a")
    assert assigns(window).name == "Ada"
  end
end

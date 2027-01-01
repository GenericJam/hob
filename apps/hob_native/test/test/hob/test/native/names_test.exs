defmodule Hob.Test.Native.NamesTest do
  # An element of a drawn UI is named as in any test. The UI itself knows its ID.
  use Hob.Test, native: [size: {320, 240}]

  defmodule Form do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <Hob.UI.input id="name" label="Name" value={@name} on_change={:name} />
        <button id="save" class="w-[80px] h-[30px]" on_click={:save}>Save</button>
        <button class="w-[80px] h-[30px]" on_click={:save}>No id</button>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, :name, name}, socket),
      do: {:noreply, Hob.Socket.assign(socket, :name, name)}

    def handle_info({:click, :save, _info}, socket),
      do: {:noreply, Hob.Socket.assign(socket, :saved, socket.assigns.name)}
  end

  defmodule Page do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div><button id="go" phx-click="go" class="w-[80px] h-[30px]">{@label}</button></div>
      """
    end
  end

  test "by its keywords, in a window", %{ui: ui} do
    window = open_window!(ui, Form, %{name: "", saved: nil})
    ui |> focus(id: "name") |> type("Ada")
    click(ui, text: "Save")
    assert assigns(window).saved == "Ada"
    assert bounds(ui, text: "Save") == bounds(ui, "save")
  end

  test "by its keywords, in a view as it was rendered last", %{ui: ui} do
    render(ui, Page, label: "Before")
    render(ui, Page, label: "Go")
    click(ui, text: "Go")
    assert_receive {:hob, ^ui, {:event, %{event: "go"}}}

    assert_raise ArgumentError, ~r/the nearest there are:.*text: "Go"/s, fn ->
      hover(ui, text: "Before")
    end
  end

  test "what can't be named says what to write", %{ui: ui} do
    open_window!(ui, Form, %{name: "", saved: nil})
    assert_raise ArgumentError, ~r/write id: "save"/, fn -> click(ui, "#save") end

    assert_raise ArgumentError, ~r/the button with text: "No id" has no id:/, fn ->
      focus(ui, text: "No id")
    end
  end
end

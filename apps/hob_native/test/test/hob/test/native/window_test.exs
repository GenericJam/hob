defmodule Hob.Test.Native.WindowTest do
  use Hob.Test, native: [size: {320, 240}]

  alias Hob.Socket
  alias Hob.Test.NativeError
  alias Hob.Windows

  @moduletag :capture_log

  defmodule Notes do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(args, _session, socket),
      do: {:ok, Socket.assign(socket, Map.merge(%{title: "", count: 0, last: nil}, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="notes" class="flex flex-col w-full h-full">
        <text id="count">Count: {@count}</text>
        <Hob.UI.input id="title" label="Title" value={@title} on_change={:title} />
        <div id="add" class="w-20 h-6" on_click={:add}><text>Add</text></div>
        <div :if={@count > 1} id="reset" class="w-20 h-6" on_click={:reset}>
          <text>Reset</text>
        </div>
        <div id="raise" class="w-20 h-6" on_click={:raise}><text>Raise</text></div>
        <div id="leave" class="w-20 h-6" on_click={:leave}><text>Leave</text></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, :add, info}, socket),
      do: {:noreply, Socket.assign(socket, count: socket.assigns.count + 1, last: info)}

    def handle_info({:click, :reset, _info}, socket),
      do: {:noreply, Socket.assign(socket, :count, 0)}

    def handle_info({:click, :raise, _info}, _socket), do: raise("no")
    def handle_info({:click, :leave, _info}, socket), do: {:noreply, Socket.close_window(socket)}

    # Only capital letters, and none after the third.
    def handle_info({:change, :title, title}, socket),
      do:
        {:noreply, Socket.assign(socket, :title, title |> String.upcase() |> String.slice(0, 3))}

    def handle_info({:count, count}, socket), do: {:noreply, Socket.assign(socket, :count, count)}
  end

  defmodule Page do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex w-full h-full">
        <img :if={@page} id="page" raster={@page} />
        <div id="next" class="w-[10px] h-[10px]"></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:page, page}, socket), do: {:noreply, Socket.assign(socket, :page, page)}
  end

  defmodule Files do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <Hob.UI.virtual_list id="files" label="Files" total_count={length(@files)} item_height={20} selected={@selected} selected_index={@selected && Enum.find_index(@files, &(&1 == @selected))} on_change={:picked} on_range={:rows} class="h-[80px]">
          {for file <- @files, do: Hob.UI.virtual_list_item(%{id: file, children: [%Hob.Element{type: :text, children: [file]}]})}
        </Hob.UI.virtual_list>
        <Hob.UI.input id="name" label="Name" value={@name} on_change={:typed} />
        <div id={<<"b", 0, 255>>} class="w-20 h-6"></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, :picked, file}, socket),
      do: {:noreply, Socket.assign(socket, :selected, file)}

    def handle_info({:change, :typed, name}, socket),
      do: {:noreply, Socket.assign(socket, :name, name)}

    def handle_info({:range, :rows, _range}, socket), do: {:noreply, socket}
  end

  test "a file's name is a row's ID, whatever bytes it has, and typed text is none", %{ui: ui} do
    cafe = <<"caf", 233, ".jpg">>
    args = %{files: ["a.jpg", cafe], selected: nil, name: ""}
    window = open_window!(ui, Files, args)

    %{x: x, y: y} = bounds(ui, "files")
    click(ui, {x + 10, y + 30})
    assert assigns(window).selected == cafe
    click(ui, {x + 10, y + 10})
    assert assigns(window).selected == "a.jpg"

    # The bytes, or the ID as the inspector shows it.
    assert bounds(ui, <<"b", 0, 255>>) == bounds(ui, "\\x:b\\x00\\xFF")

    focus(ui, "name")
    type(ui, "\\x:caf\\xE9.jpg")
    assert assigns(window).name == "\\x:caf\\xE9.jpg"

    # Without drawing, too.
    window = open_window!(Files, args)
    change(window, :picked, cafe)
    assert assigns(window).selected == cafe
  end

  test "a picture is drawn at its size, and a tree has it", %{ui: ui} do
    window = open_window!(ui, Page, %{page: nil})
    assert %{x: 0.0} = bounds(ui, "next")

    {:ok, page} = Hob.Picture.new(Hob.Raster.new(30, 20, :binary.copy(<<255, 0, 0, 255>>, 600)))
    send_view(window, {:page, page})
    assert %{x: 30.0} = bounds(ui, "next")
    assert %{children: [%{attrs: %{raster: ^page}}, _next]} = tree(window)
  end

  test "a click goes to the window's process, and its answer is drawn", %{ui: ui} do
    window = open_window!(ui, Notes, %{count: 1})
    assert_raise NativeError, fn -> bounds(ui, "reset") end

    click(ui, "add")
    assert %{count: 2, last: %{modifiers: []}} = assigns(window)
    assert %{height: 24.0} = bounds(ui, "reset")

    click(ui, "reset")
    assert assigns(window).count == 0
    assert_raise NativeError, fn -> bounds(ui, "reset") end
    refute_received {:hob, _ui, {:event, _event}}
  end

  test "what is typed is what the window makes of it", %{ui: ui} do
    window = open_window!(ui, Notes, %{})
    focus(ui, "title")
    type(ui, "a")
    type(ui, "b")
    assert assigns(window).title == "AB"
    assert accessible(ui, "title").value == "AB"

    type(ui, "c")
    type(ui, "d")
    assert assigns(window).title == "ABC"
    assert accessible(ui, "title").value == "ABC"
  end

  test "what comes from elsewhere is drawn before the next step", %{ui: ui} do
    window = open_window!(ui, Notes, %{})
    send_view(window, {:count, 5})
    click(ui, "reset")
    assert assigns(window).count == 0

    send(Windows.whereis(window.windows, :main), {:count, 7})
    assert aria_snapshot(ui) =~ "Count: 7"

    window |> click(:reset) |> click(:add)
    assert aria_snapshot(ui) =~ "Count: 1"
  end

  test "a failing callback fails the test", %{ui: ui} do
    window = open_window!(ui, Notes, %{count: 3})
    assert_raise RuntimeError, "no", fn -> click(ui, "raise") end
    click(ui, "add")
    assert assigns(window).count == 4
  end

  test "a window that has closed can't be clicked", %{ui: ui} do
    open_window!(ui, Notes, %{})
    click(ui, "leave")
    assert_raise ArgumentError, "window :main is closed", fn -> click(ui, "add") end
  end

  test "a UI shows one window and nothing else", %{ui: ui} do
    open_window!(ui, Notes, %{})
    assert_raise NativeError, ~r/shows a window already/, fn -> open_window!(ui, Notes, %{}) end

    assert_raise NativeError, ~r/shows a Hob.Window/, fn ->
      render(ui, Hob.Test.Native.WindowTest.View, %{})
    end
  end
end

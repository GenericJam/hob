defmodule Hob.Windows.MenusE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Told

  test "menus say once that they can't be shown yet, whenever they come", %{windows: windows} do
    defmodule WithMenus do
      use Hob.Window

      @impl Hob.Window
      def render(assigns), do: ~HOB"<div><text>{length(assigns.items)}</text></div>"

      @impl Hob.Window
      def menus(%{items: []}), do: []

      def menus(assigns),
        do: [{"File", for(item <- assigns.items, do: Hob.Menu.item(item, item))}]

      @impl Hob.Window
      def handle_info({:item, item}, socket),
        do: {:noreply, Hob.Socket.update(socket, :items, &[item | &1])}
    end

    said = fn log -> length(String.split(log, "has menus, which can't be shown yet")) - 1 end
    {{:ok, _id, pid}, log} = with_log(fn -> open(windows, :menus, WithMenus, %{items: []}) end)
    assert said.(log) == 0

    log =
      capture_log(fn ->
        for item <- ["Save", "Open", "Print"] do
          send(pid, {:item, item})
          %{} = assigns(windows, :menus)
        end
      end)

    assert said.(log) == 1
  end

  @tag x11()
  test "the menus of Hob.Runtime stay out of these windows", %{windows: windows} do
    args = %{tag: :all, stay: false}
    {:ok, before, _pid} = open(windows, :before, Told, args)
    Linux.move_window!(Linux.window_id!("before"), 500, 0)
    top = top(before, "before")

    {:ok, runtime} = Backend.start_runtime()
    {:ok, lines} = Hob.Display.Native.menu_lines([{"File", [{"Save", "save", nil}]}])

    on_exit(fn ->
      Backend.set_menus(runtime, [])
      Backend.stop_runtime(runtime)
    end)

    # They are drawn above the contents of a window, at once and in every later one.
    {:ok, _} = Backend.set_menus(runtime, lines)
    {:ok, later, _pid} = open(windows, :later, Told, args)
    assert top(later, "later") == top
    refute eventually(fn -> top(before, "before") != top end, 20)
  end

  # How far down the contents of a `Told` begin.
  defp top(id, title) do
    {:ok, runtime} = GPUI.runtime(id)

    # Only the frames after this say where things are, and a window that nothing happens to draws none.
    {:ok, _layout} = Backend.inspect_layout(runtime, id)
    Linux.resize!(Linux.window_id!(title), 410, 300)
    element(id, "all").y
  end
end

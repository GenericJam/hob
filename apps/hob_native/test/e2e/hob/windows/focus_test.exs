defmodule Hob.Windows.FocusE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Socket
  alias Hob.TestSupport.Desktop.Linux

  defmodule Fields do
    @moduledoc "Shows the fields in `:shown`, and runs `{:run, fun}` on its socket."
    use Hob.Window

    alias Hob.UI

    @impl Hob.Window
    def mount(args, _session, socket),
      do: {:ok, Socket.assign(socket, Map.merge(%{shown: ["first"], asking: false}, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="page" class="flex flex-col w-full h-full bg-white text-black">
        <Hob.UI.input :for={id <- assigns.shown} id={id} label={id} value="" on_change={{:text, id}} />
        <UI.Overlay.dialog id="ask" open={assigns.asking} title="Name?" width={300} on_change={:asking}>
          <:trigger><text>Ask</text></:trigger>
          <:content>
            <Hob.UI.input id="answer" label="Answer" value="" on_change={{:text, "answer"}} />
          </:content>
        </UI.Overlay.dialog>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:run, fun}, socket), do: {:noreply, fun.(socket)}
    def handle_info({:window, _what, _value}, socket), do: {:noreply, socket}

    def handle_info(message, socket) do
      send(socket.assigns.test, {:heard, message})
      {:noreply, socket}
    end
  end

  defp open_fields(windows, module \\ Fields, args) do
    {:ok, id, pid} = open(windows, :fields, module, args)
    assert_receive {:heard, {:window, :focus}}, 5_000
    {id, pid}
  end

  defp has_focus?({window_id, _pid}, id) do
    {:ok, runtime} = GPUI.runtime(window_id)
    {:ok, layout} = Backend.inspect_layout(runtime, window_id)
    Enum.any?(layout.elements, &(&1.id == id and &1.focused))
  end

  # Which field gets a letter typed now.
  defp typed_in(letter) do
    Linux.press_fast!([letter], 0)
    assert_receive {:heard, {:change, {:text, id}, ^letter}}, 5_000
    id
  end

  defp focus(windows, {_id, pid}, change \\ & &1, id) do
    send(pid, {:run, &(&1 |> Socket.focus(id) |> change.())})
    %{} = assigns(windows, :fields)
  end

  @tag x11()
  test "a field that has just appeared gets the focus, also in a dialog", %{windows: windows} do
    window = open_fields(windows, %{})
    focus(windows, window, "first")
    assert eventually(fn -> has_focus?(window, "first") end)
    assert typed_in("a") == "first"

    focus(windows, window, &Socket.assign(&1, :shown, ["first", "second"]), "second")
    assert eventually(fn -> has_focus?(window, "second") end)
    assert typed_in("b") == "second"

    focus(windows, window, &Socket.assign(&1, :asking, true), "answer")
    assert eventually(fn -> has_focus?(window, "answer") end)
    assert typed_in("c") == "answer"
  end

  @tag x11()
  test "in mount/3 too, and the last one asked for has it", %{windows: windows} do
    defmodule Starts do
      use Hob.Window

      @impl Hob.Window
      def mount(args, session, socket) do
        {:ok, socket} = Fields.mount(Map.put(args, :shown, ["first", "second"]), session, socket)
        {:ok, socket |> Socket.focus("first") |> Socket.focus("second")}
      end

      @impl Hob.Window
      defdelegate render(assigns), to: Fields

      @impl Hob.Window
      defdelegate handle_info(message, socket), to: Fields
    end

    window = open_fields(windows, Starts, %{})
    assert eventually(fn -> has_focus?(window, "second") end)
    assert typed_in("a") == "second"
  end

  @tag x11()
  test "an id that isn't there is named in the log, and the focus stays", %{windows: windows} do
    window = open_fields(windows, %{shown: ["first", "gone"]})
    focus(windows, window, "gone")
    assert eventually(fn -> has_focus?(window, "gone") end)
    focus(windows, window, "first")
    assert eventually(fn -> has_focus?(window, "first") end)

    for {id, change} <- [
          {"nowhere", & &1},
          {"gone", &Socket.assign(&1, :shown, ["first"])},
          {"page", & &1}
        ] do
      log =
        capture_log(fn ->
          focus(windows, window, change, id)
          # The answer comes a few frames later.
          Process.sleep(1_000)
          %{} = assigns(windows, :fields)
        end)

      assert log =~ "asked for the focus for #{inspect(id)}"
      assert typed_in("a") == "first"
    end
  end
end

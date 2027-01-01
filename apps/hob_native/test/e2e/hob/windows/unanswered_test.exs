defmodule Hob.Windows.UnansweredE2ETest do
  # The question about a window whose process hangs, on the screen. When it is asked is tested in
  # `Hob.Windows.UnansweredTest`.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.OwnVM
  alias Hob.Windows

  defmodule Draft do
    @moduledoc "Hangs on `:hang` until it is sent `:go`, and stays when it is asked to close."
    use Hob.Window

    @impl Hob.Window
    def mount(args, _session, socket), do: {:ok, assign(socket, Map.put(args, :text, ""))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="all" class="w-full h-full bg-white">
        <Hob.UI.input id="field" label="Text" focus_request={1} value={@text} on_change={:text} />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(:hang, socket) do
      send(socket.assigns.test, :hangs)
      receive do: (:go -> {:noreply, socket})
    end

    def handle_info({:change, :text, text}, socket) do
      send(socket.assigns.test, {:typed, text})
      {:noreply, assign(socket, :text, text)}
    end

    def handle_info(_other, socket), do: {:noreply, socket}

    @impl Hob.Window
    def handle_close(socket), do: {:stay, socket}

    @impl Hob.Window
    def terminate(_reason, socket), do: send(socket.assigns.test, :terminated)
  end

  # Opens one that hangs, clicks its close button and waits until the question is there.
  defp asked(opts) do
    :ok = stop_supervised(Windows)
    opts = Keyword.merge([native: GPUI, app_name: "Notes", appearance: :light], opts)
    windows = start_supervised!({Windows, opts}, id: :asks)
    {:ok, id, pid} = open(windows, :draft, Draft, %{})
    window = Linux.window_id!("draft")
    Linux.focus!(window)
    await_drawn(id)
    send(pid, :hang)
    assert_receive :hangs, 5_000
    clicked = System.monotonic_time(:millisecond)
    Linux.close_window!(window)
    assert eventually(fn -> status(windows) == :not_responding end, 400)
    waited = System.monotonic_time(:millisecond) - clicked
    assert eventually(fn -> close_button(id) != nil end)

    %{windows: windows, id: id, pid: pid, window: window, waited: waited}
  end

  defp status(windows) do
    with [%{status: status}] <- Windows.list(windows, timeout: 100), do: status
  end

  # A point on the button Close, the only thing here in that red, or nil without a question.
  defp close_button(id) do
    runtime = await_drawn(id)
    {:ok, %{png: png}} = Backend.capture_window(runtime, id, [0.0, 0.0, 400.0, 300.0])
    {:ok, width, _height, pixels} = Backend.decode_image(png)

    with {at, 4} <- :binary.match(pixels, <<0xDC, 0x26, 0x26, 0xFF>>) do
      pixel = div(at, 4)
      {rem(pixel, width) + 3, div(pixel, width) + 3}
    else
      :nomatch -> nil
    end
  end

  defp press(keys), do: Linux.press_fast!(keys, 100)

  @tag x11()
  test "is there after 5 seconds, and Tab and Enter close the window" do
    asked = asked([])
    assert asked.waited in 4_900..9_000
    monitor = Process.monitor(asked.pid)
    press(~w(Tab Return))
    assert_receive {:DOWN, ^monitor, :process, _pid, :killed}, 5_000
    assert eventually(fn -> gone?("draft") end)
    assert Windows.list(asked.windows) == []
    refute_received :terminated
  end

  @tag x11()
  test "Enter and Escape wait, what is typed meanwhile goes nowhere, and then the field has the focus again" do
    %{windows: windows, pid: pid, window: window} = asked(close_timeout: 200)
    press(~w(x Return))
    assert eventually(fn -> status(windows) == :busy end)
    Linux.close_window!(window)
    assert eventually(fn -> status(windows) == :not_responding end)
    press(~w(Tab y Escape))
    assert eventually(fn -> status(windows) == :busy end)

    send(pid, :go)
    assert eventually(fn -> status(windows) == :ok end)
    press(~w(z))
    assert_receive {:typed, "z"}, 5_000
    assert Windows.whereis(windows, :draft) == pid
  end

  @tag x11()
  test "goes away when the window answers, and comes again" do
    %{windows: windows, id: id, pid: pid, window: window} = asked(close_timeout: 200)
    send(pid, :go)
    assert eventually(fn -> close_button(id) == nil end)
    assert status(windows) == :ok

    send(pid, :hang)
    assert_receive :hangs, 5_000
    Linux.close_window!(window)
    assert eventually(fn -> close_button(id) != nil end)
    {x, y} = close_button(id)
    Linux.click!(window, x, y)
    assert eventually(fn -> gone?("draft") end)
    refute_received :terminated
  end

  @script ~S"""
  defmodule Hangs do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: %Hob.Element{type: :div, attrs: [id: "all"]}

    @impl Hob.Window
    def handle_info(:hang, _socket), do: Process.sleep(:infinity)
    def handle_info(_other, socket), do: {:noreply, socket}
  end

  {:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Notes", close_timeout: 200)
  {:ok, id, pid} = Hob.Windows.open(windows, :hangs, Hangs, %{}, title: "Hangs")
  {:ok, runtime} = Hob.Native.GPUI.runtime(id)
  {:ok, _tree} = Hob.Native.Backend.os_accessibility(runtime, id)
  send(pid, :hang)
  {:ok, _} = Hob.Native.Backend.inject_event(runtime, %{type: :window_close_request, window_id: id})

  await = fn await, tries ->
    {:ok, tree} = Hob.Native.Backend.os_accessibility(runtime, id)
    question = Enum.find_index(tree.nodes, &(&1.role == "alert"))

    cond do
      question -> {question, tree.nodes}
      tries == 0 -> raise "no question in " <> inspect(tree, limit: :infinity)
      true -> Process.sleep(100) && await.(await, tries - 1)
    end
  end

  {question, nodes} = await.(await, 100)
  IO.puts("read: " <> Enum.at(nodes, question).name)

  for %{role: "button", parent: ^question} = button <- nodes,
      do: IO.puts("button: #{button.name} #{"focused" in button.states}")

  System.halt(0)
  """

  @tag :tmp_dir
  @tag screen_reader()
  test "a screen reader finds it, with the focus on Wait", %{tmp_dir: home} do
    said = OwnVM.run!(@script, OwnVM.screen_reader!(home))

    assert said =~
             "read: Notes isn't responding. If you close it, what you haven't saved is lost."

    assert said =~ "button: Wait true"
    assert said =~ "button: Close false"
  end
end

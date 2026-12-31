defmodule Hob.Windows.CoordinatorE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Told
  alias Hob.Windows

  defmodule Stuck do
    @moduledoc "Stays in `mount/3` for ever if the agent `:gate` says `:shut`."
    use Hob.Window

    @impl Hob.Window
    def mount(args, _session, socket) do
      if Agent.get(args.gate, & &1) == :shut do
        send(args.test, {:mounting, self()})
        Process.sleep(:infinity)
      end

      {:ok, socket}
    end

    @impl Hob.Window
    def render(_assigns), do: ~HOB"<div><text>Ready</text></div>"
  end

  describe "the user" do
    @tag x11()
    test "asks to close, and the window decides", %{windows: windows} do
      {:ok, _id, staying} = open(windows, :stays, Told, %{tag: :a, stay: true})
      Linux.close_window!(Linux.window_id!("stays"))
      assert_receive {:asked_to_close, ^staying}, 5_000
      assert Windows.whereis(windows, :stays) == staying
      assert %{window: :on_screen} = Linux.window_presence!(nil, "stays")

      {:ok, _id, going} = open(windows, :goes, Told, %{tag: :a, stay: false})
      monitor = Process.monitor(going)
      Linux.close_window!(Linux.window_id!("goes"))
      assert_receive {:DOWN, ^monitor, :process, ^going, :normal}, 5_000
      assert eventually(fn -> gone?("goes") end)
      assert Windows.whereis(windows, :goes) == nil
    end

    @tag x11()
    test "moves the focus, and each window hears of it", %{windows: windows} do
      {:ok, _id, a} = open(windows, :a, Told, %{tag: :a, stay: false})
      assert_receive {:told, ^a, {:window, :focus}}, 5_000
      {:ok, _id, b} = open(windows, :b, Told, %{tag: :b, stay: false})
      assert_receive {:told, ^b, {:window, :focus}}, 5_000

      Linux.focus!(Linux.window_id!("a"))
      assert_receive {:told, ^a, {:window, :focus}}, 5_000
      assert focused(windows) == [:a]

      :ok = Windows.focus(windows, :b)
      assert_receive {:told, ^b, {:window, :focus}}, 5_000
      assert focused(windows) == [:b]
      refute_received {:told, _pid, _message}
    end
  end

  describe "a window whose process dies" do
    @tag x11()
    test "again and again keeps its place until it is given up on", %{windows: windows} do
      {:ok, _id, _pid} = open(windows, :loop, Told, %{tag: :a, stay: false})
      window = Linux.window_id!("loop")

      for _restart <- 1..5 do
        pid = Windows.whereis(windows, :loop)
        Process.exit(pid, :kill)
        # The new process hears that its window has the focus once it has the window.
        assert_receive {:told, new, {:window, :focus}} when new != pid, 5_000
        assert Linux.window_id!("loop") == window
        flush_told()
      end

      Process.exit(Windows.whereis(windows, :loop), :kill)
      assert eventually(fn -> gone?("loop") end)
      assert Windows.whereis(windows, :loop) == nil
    end

    @tag x11()
    test "can be closed while the next one is stuck", %{windows: windows} do
      gate = start_supervised!({Agent, fn -> :open end})
      {:ok, _id, pid} = open(windows, :stuck, Stuck, %{gate: gate})
      window = Linux.window_id!("stuck")
      Agent.update(gate, fn _open -> :shut end)
      Process.exit(pid, :kill)
      assert_receive {:mounting, stuck}, 5_000
      monitor = Process.monitor(stuck)
      assert Linux.window_id!("stuck") == window

      Linux.close_window!(window)
      assert_receive {:DOWN, ^monitor, :process, ^stuck, :killed}, 5_000
      assert eventually(fn -> gone?("stuck") end)
      Agent.update(gate, fn _shut -> :open end)
      assert {:ok, _id, _pid} = open(windows, :stuck, Stuck, %{gate: gate})
    end
  end

  defp flush_told do
    receive do
      {:told, _pid, _message} -> flush_told()
    after
      0 -> :ok
    end
  end
end

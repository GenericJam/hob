defmodule Hob.Windows.LastWindowTest do
  # One native side for all, and `config :hob, :stay_running` is the VM's.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Hob.Socket
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Windows

  @moduletag :capture_log

  setup do
    start_supervised!({Fake, subscriber: self()})
    :ok
  end

  # Ends the app as `System.stop/1` would, but tells the test.
  defp start(opts) do
    test = self()

    defaults = [
      native: Fake,
      on_last_window_closed: :quit,
      on_quit: fn -> send(test, :ended) end,
      open: [{:main, Scripted}]
    ]

    windows = start_supervised!({Windows, Keyword.merge(defaults, opts)})
    Windows.observe(windows, self())
    windows
  end

  defp close_by_user(windows, name) do
    [%{id: id}] = Enum.filter(Windows.list(windows), &(&1.name == name))
    Fake.push(id, {:window, :close_request})
  end

  defp refute_end do
    refute_receive :ended, 50
    refute_received :hob_last_window_closed
  end

  defp assert_end_once do
    assert_receive :hob_last_window_closed
    assert_receive :ended
    refute_end()
  end

  describe "the app ends once no window is left:" do
    test "the user closed the last one, and not the one before" do
      windows = start(open: [{:main, Scripted}, {:other, Scripted}])
      close_by_user(windows, :other)
      refute_end()
      close_by_user(windows, :main)
      assert_end_once()
    end

    test "the app closed it, or it closed itself" do
      windows = start([])
      :ok = Windows.close(windows, :main)
      assert_end_once()

      {:ok, _id, pid} = Windows.open(windows, :main, Scripted)
      send(pid, {:run, &Socket.close_window/1})
      assert_end_once()
    end

    test "the user closed it between two of its processes" do
      test = self()
      gate = start_supervised!({Agent, fn -> :open end})

      mount = fn _session, socket ->
        send(test, {:mounting, self()})
        if Agent.get(gate, & &1) == :shut, do: Process.sleep(:infinity), else: {:ok, socket}
      end

      windows = start(open: [{:main, Scripted, %{mount: mount}}])
      assert_receive {:mounting, pid}
      [%{id: id}] = Windows.list(windows)
      Agent.update(gate, fn _open -> :shut end)
      Process.exit(pid, :kill)
      assert_receive {:mounting, _next}
      refute_end()
      send(windows, {:hob_close_request, id})
      assert_end_once()
    end

    test "it was given up on after it had crashed too often" do
      windows = start(max_restarts: 1)
      Process.exit(Windows.whereis(windows, :main), :kill)
      refute_end()
      Process.exit(Windows.whereis(windows, :main), :kill)
      assert_end_once()
    end

    test "it crashed and can't be mounted again" do
      gate = start_supervised!({Agent, fn -> :ok end})

      mount = fn _session, socket ->
        if Agent.get_and_update(gate, &{&1, :error}) == :ok,
          do: {:ok, socket},
          else: {:error, :no}
      end

      windows = start(open: [{:main, Scripted, %{mount: mount}}])
      Process.exit(Windows.whereis(windows, :main), :kill)
      assert_end_once()
    end

    test "the window that was to follow it couldn't open" do
      fails = fn _session, _socket -> {:error, :no} end

      close = fn socket ->
        {:close, Socket.open_window(socket, :next, Scripted, %{mount: fails})}
      end

      windows = start(open: [{:main, Scripted, %{close: close}}])
      close_by_user(windows, :main)
      assert_end_once()
    end

    test "all of the first ones closed themselves" do
      closes = fn _session, socket -> {:ok, Socket.close_window(socket)} end
      opens = fn _session, socket -> {:ok, socket} end

      windows =
        start(open: [{:gone, Scripted, %{mount: closes}}, {:main, Scripted, %{mount: opens}}])

      refute_end()
      close_by_user(windows, :main)
      assert_end_once()
    end
  end

  describe "a task with on_close: :finish" do
    test "outlives the last window, and the app ends once it is done" do
      windows = start([])
      task = save(windows)
      close_by_user(windows, :main)
      assert_receive :hob_last_window_closed
      refute_receive :ended, 50
      assert {:error, :closed} = Windows.open(windows, :late, Scripted)
      send(task, :go)
      assert_receive :ended
      refute_end()
    end

    test "that hangs is ended when its time is up" do
      windows = start(close_timeout: 30)
      monitor = windows |> save() |> Process.monitor()
      :ok = Windows.close(windows, :main)
      assert_receive :ended
      assert_received {:DOWN, ^monitor, :process, _task, :killed}
    end
  end

  # Starts a task in the window that is done when it is told :go.
  defp save(windows) do
    test = self()

    save = fn ->
      send(test, {:saving, self()})
      receive do: (:go -> :ok)
    end

    send(
      Windows.whereis(windows, :main),
      {:run, &Socket.start_async(&1, :save, save, on_close: :finish)}
    )

    assert_receive {:saving, task}
    task
  end

  describe "it goes on" do
    test "while a window that the last one opened is coming" do
      close = fn socket -> {:close, Socket.open_window(socket, :next, Scripted)} end
      windows = start(open: [{:main, Scripted, %{close: close}}])
      close_by_user(windows, :main)
      assert_receive {:hob_fake, :close, _id, _dropped}
      refute_end()
      assert [%{name: :next}] = Windows.list(windows)
      close_by_user(windows, :next)
      assert_end_once()
    end

    test "while the process of the last one is being restarted" do
      windows = start([])
      pid = Windows.whereis(windows, :main)
      Process.exit(pid, :kill)
      refute_end()
      assert [%{name: :main, status: :ok}] = Windows.list(windows)
    end

    test "while the first windows are still being opened, though one has closed already" do
      test = self()

      mount = fn _session, socket ->
        send(test, {:mounting, self()})
        receive do: (:go -> {:ok, socket})
      end

      starter =
        spawn(fn ->
          {:ok, windows} =
            Windows.start_link(
              native: Fake,
              on_last_window_closed: :quit,
              on_quit: fn -> send(test, :ended) end,
              open: [{:splash, Scripted, %{mount: mount}}, {:main, Scripted}]
            )

          send(test, {:started, windows})
          Process.sleep(:infinity)
        end)

      on_exit(fn -> kill(starter) end)
      assert_receive {:mounting, splash}
      # It can't ask for the second window now.
      :erlang.suspend_process(starter)
      send(splash, :go)
      assert_receive {:hob_fake, :open, id, _frame, _drained}
      monitor = Process.monitor(splash)
      send(splash, {:run, &Socket.close_window/1})
      assert_receive {:DOWN, ^monitor, :process, ^splash, _reason}
      assert_receive {:hob_fake, :close, ^id, _dropped}
      refute_end()

      :erlang.resume_process(starter)
      assert_receive {:started, windows}
      # It ends some time after the starter, and the next test may ask which run.
      on_exit(fn -> kill(windows) end)
      Windows.observe(windows, self())
      assert [%{name: :main}] = Windows.list(windows)
      refute_end()
      close_by_user(windows, :main)
      assert_end_once()
    end

    test "if no window was ever open, or one can't be opened" do
      windows = start(open: [])
      refute_end()

      {:error, _no} =
        Windows.open(windows, :bad, Scripted, %{mount: fn _, _ -> {:error, :no} end})

      refute_end()
    end

    test "when the supervisor stops its windows" do
      start([])
      :ok = stop_supervised(Windows)
      refute_end()
    end

    test "with :stay, and in tests by default" do
      for opts <- [[on_last_window_closed: :stay], []] do
        test = self()
        ended = [on_quit: fn -> send(test, :ended) end]

        windows =
          start_supervised!({Windows, [native: Fake, open: [{:main, Scripted}]] ++ ended ++ opts})

        Windows.observe(windows, self())
        :ok = Windows.close(windows, :main)
        assert_receive :hob_last_window_closed
        refute_end()
        assert Windows.list(windows) == []
        :ok = stop_supervised(Windows)
      end
    end
  end

  test "a function decides by itself, and may use the windows" do
    test = self()
    {:ok, server} = Agent.start_link(fn -> nil end)

    decide = fn ->
      windows = Agent.get(server, & &1)
      send(test, {:decides, Windows.list(windows)})
      Windows.quit(windows)
    end

    windows = start(on_last_window_closed: decide)
    Agent.update(server, fn nil -> windows end)
    close_by_user(windows, :main)
    assert_receive {:decides, []}
    assert_end_once()
  end

  test "anything else is refused" do
    for wish <- [:close, fn _one -> :ok end, nil] do
      assert_raise ArgumentError, ~r/:on_last_window_closed must be/, fn ->
        Windows.start_link(native: Fake, on_last_window_closed: wish)
      end
    end
  end

  test "Quit tells of the last window too, and ends the app once" do
    windows = start(open: [{:main, Scripted}, {:other, Scripted}])
    :ok = Windows.quit(windows)
    assert_end_once()
  end

  describe "config :hob, :stay_running" do
    setup do
      Application.put_env(:hob, :stay_running, true)
      on_exit(fn -> Application.delete_env(:hob, :stay_running) end)
    end

    test "wins over the last window, Quit and :on_quit, and reopen/1 goes on from there" do
      windows = start([])

      log =
        capture_log(fn ->
          close_by_user(windows, :main)
          assert_receive :hob_last_window_closed
          assert_receive {:hob_quit_ended, :quit}
        end)

      assert log =~ "Hob.Windows.reopen() opens the first windows again"
      refute_end()

      :ok = Windows.reopen(windows)
      assert_receive {:hob_fake, :open, _first, _frame, _drained}
      assert_receive {:hob_fake, :open, _again, _frame, _drained}
      :ok = Windows.quit(windows)
      assert_receive :hob_last_window_closed
      refute_end()
      assert Process.alive?(windows)
    end

    test "reopening while something is still saved waits for it" do
      windows = start([])
      task = save(windows)
      close_by_user(windows, :main)
      assert_receive :hob_last_window_closed
      :ok = Windows.reopen(windows)
      assert [] = Windows.list(windows)
      send(task, :go)
      assert_receive {:hob_quit_ended, :quit}
      assert [%{name: :main}] = opened(windows)
    end

    test "the windows are asked all the same" do
      stays = fn socket -> {:stay, socket} end
      windows = start(open: [{:main, Scripted, %{close: stays}}])
      :ok = Windows.quit(windows)
      assert_receive {:hob_quit_ended, :open}
      assert [%{name: :main}] = Windows.list(windows)
    end
  end

  describe "reopening" do
    test "opens those of :open that aren't open, with their first args" do
      windows =
        start(
          on_last_window_closed: :stay,
          open: [{:main, Scripted, %{count: 1}}, {:log, Scripted}]
        )

      main = Windows.whereis(windows, :main)
      :ok = Windows.close(windows, :log)
      :ok = Windows.reopen(windows)
      assert [%{name: :main, pid: ^main}, %{name: :log}] = Windows.list(windows)

      :ok = Windows.close(windows, :main)
      :ok = Windows.close(windows, :log)
      :ok = Windows.reopen()
      assert [%{name: :main, assigns: %{count: 1}}, %{name: :log}] = opened(windows)
    end

    test "a click on the Dock opens them only if there is no window" do
      windows = start(on_last_window_closed: :stay, open: [{:main, Scripted}, {:log, Scripted}])
      :ok = Windows.close(windows, :log)
      send(windows, :hob_reopen)
      assert [%{name: :main}] = Windows.list(windows)

      :ok = Windows.close(windows, :main)
      send(windows, :hob_reopen)
      assert [%{name: :main}, %{name: :log}] = opened(windows)
    end

    test "without an argument it says which there are if that isn't clear" do
      assert_raise ArgumentError, ~r/no Hob.Windows runs here/, fn -> Windows.reopen() end

      start([])
      # The screen has one. A test may have several.
      start_supervised!({Windows, native: Hob.Test.Native, name: __MODULE__}, id: :second)

      assert_raise ArgumentError, ~r/several .*: #PID.*Hob.Windows.LastWindowTest/, fn ->
        Windows.reopen()
      end
    end
  end

  # Once none is opening any more.
  defp opened(windows) do
    list = Windows.list(windows)
    if Enum.all?(list, &(&1.status == :ok)), do: list, else: opened(windows)
  end

  test "a window whose process has just died is listed as restarting" do
    test = self()

    mount = fn _session, socket ->
      send(test, {:mounting, self()})
      receive do: (:go -> {:ok, socket})
    end

    start_it =
      Task.async(fn ->
        {:ok, windows} =
          Windows.start_link(native: Fake, open: [{:main, Scripted, %{mount: mount}}])

        Process.unlink(windows)
        windows
      end)

    assert_receive {:mounting, pid}
    send(pid, :go)
    windows = Task.await(start_it)
    on_exit(fn -> kill(windows) end)

    Process.exit(pid, :kill)
    assert_receive {:mounting, next}
    assert [%{name: :main, status: :restarting, assigns: nil}] = Windows.list(windows)
    send(next, :go)
  end

  test "a window that dies while it is asked how it is, is still listed" do
    windows = start([])

    for _round <- 1..4 do
      pid = Windows.whereis(windows, :main)
      # It dies with the question in its mailbox.
      :ok = :sys.suspend(pid)
      list = Task.async(fn -> Windows.list(windows) end)
      wait_for_question(pid)
      Process.exit(pid, :kill)
      assert [%{name: :main, status: status}] = Task.await(list)
      assert status in [:restarting, :ok]
    end
  end

  defp kill(pid) do
    monitor = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^pid, _reason}
  end

  defp wait_for_question(pid) do
    case Process.info(pid, :message_queue_len) do
      {:message_queue_len, 0} -> wait_for_question(pid)
      _some -> :ok
    end
  end
end

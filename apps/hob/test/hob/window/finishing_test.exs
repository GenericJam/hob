defmodule Hob.Window.FinishingTest do
  # The tasks say that they have begun, and wait for a word from the test.
  use Hob.Test, async: true

  import ExUnit.CaptureLog

  alias Hob.Window.Async
  alias Hob.Window.Finishing
  alias Hob.Windows

  defmodule Writer do
    use Hob.Window

    @impl Hob.Window
    def render(_assigns), do: ~HOB|<text>Notes</text>|

    @impl Hob.Window
    def handle_info({:run, fun}, socket), do: {:noreply, fun.(socket)}

    # A window that takes its time to end, until the test says so.
    @impl Hob.Window
    def terminate(_reason, socket) do
      if socket.assigns[:slow?] do
        send(socket.assigns.test, {:ending, self()})
        receive do: (:end -> :ok)
      end
    end

    @impl Hob.Window
    def handle_async(name, outcome, socket) do
      send(socket.assigns.test, {:heard, name, outcome})
      {:noreply, socket}
    end
  end

  defp open!(opts \\ []), do: open_window!(Writer, %{test: self()}, opts)
  defp run(window, fun), do: send_view(window, {:run, fun})

  defp save(window, label, name \\ :save) do
    fun = task(label)
    run(window, &Hob.Socket.start_async(&1, name, fun, on_close: :finish))
  end

  defp task(label) do
    test = self()

    fn ->
      send(test, {:began, label, self()})

      receive do
        {:go, result} -> send(test, {:done, label}) && result
      end
    end
  end

  defp began(label) do
    assert_receive {:began, ^label, task}, 5_000
    task
  end

  defp go(task, result \\ :ok), do: send(task, {:go, result})

  defp process(window), do: Windows.whereis(window.windows, window.name)

  defp queues(window), do: Windows.unfinished(window.windows, window.name)

  # Ends a window's process and waits for the next one, which is another.
  defp crash(window) do
    pid = process(window)
    Process.exit(pid, :kill)
    assigns(window)
    refute process(window) == pid
  end

  defp start_windows(opts) do
    test = self()
    quit = fn -> send(test, :quit) end
    opts = Keyword.merge([native: Hob.Test.Native, on_quit: quit], opts)
    start_supervised!({Windows, opts})
  end

  describe "a task that finishes" do
    test "gives its outcome to the window, as any other" do
      window = open!()
      save(window, 1)
      go(began(1), 42)
      assert_receive {:heard, :save, {:ok, 42}}, 5_000
      await(fn -> queues(window) == [] end)
    end

    test "runs on when its window closes, and the log says how it ended" do
      windows = start_windows([])

      for {result, said} <- [
            {:ok, "the task :save of window :main finished after its window had closed"},
            {{:error, :disk_full}, "gave an error: {:error, :disk_full}"}
          ] do
        window = open!(in: windows)
        save(window, result)
        task = began(result)
        assert close_window(window) == :closed
        assert ended_tasks(window) == []

        log =
          capture_log(fn ->
            go(task, result)
            assert_receive {:done, ^result}, 5_000
            await_async(window)
          end)

        assert log =~ said
      end
    end

    test "runs on when its window crashes, and the next process doesn't hear of it" do
      window = open!()
      save(window, 1)
      task = began(1)
      capture_log(fn -> crash(window) end)
      go(task)
      assert_receive {:done, 1}, 5_000
      await(fn -> queues(window) == [] end)
      assigns(window)
      refute_received {:heard, _name, _outcome}
    end

    test "fails while its window is in terminate/2: the log says so, as nobody heard it" do
      window = open!()
      fun = task(:delete)

      closes = fn socket ->
        socket
        |> Hob.Socket.assign(:slow?, true)
        |> Hob.Socket.start_async(:delete, fun, on_close: :finish)
        |> Hob.Socket.close_window()
      end

      send(process(window), {:run, closes})
      assert_receive {:ending, pid}, 5_000

      log =
        capture_log(fn ->
          go(began(:delete), {:error, :disk_full})
          assert_receive {:done, :delete}, 5_000
          send(pid, :end)
          await(fn -> queues(window) == [] end)
        end)

      assert log =~ "the task :delete of window :main"
      assert log =~ "{:error, :disk_full}"
      refute_received {:heard, _name, _outcome}
    end

    test "has an outcome that reached a window which was killed before it read it" do
      window = open!()
      save(window, 1)
      task = began(1)
      pid = process(window)
      :sys.suspend(pid)

      log =
        capture_log(fn ->
          go(task, {:error, :disk_full})
          assert_receive {:done, 1}, 5_000
          await(fn -> {:message_queue_len, 1} == Process.info(pid, :message_queue_len) end)
          Process.exit(pid, :kill)
          await(fn -> queues(window) == [] end)
        end)

      assert log =~ "{:error, :disk_full}"
    end

    test "is started by the callback that closes the window, and another one isn't" do
      window = open!()
      test = self()
      delete = task(:delete)

      run(window, fn socket ->
        socket
        |> Hob.Socket.start_async(:search, fn -> send(test, :searched) end)
        |> Hob.Socket.start_async(:delete, delete, on_close: :finish)
        |> Hob.Socket.close_window()
      end)

      go(began(:delete))
      await_async(window)
      assert_received {:done, :delete}
      refute_received :searched
    end

    test "tells what it raised by its name, in production without the message" do
      for shown? <- [true, false] do
        windows =
          start_supervised!({Windows, native: Hob.Test.Native, dev_warnings: shown?}, id: shown?)

        window = open!(in: windows)

        log =
          capture_log(fn ->
            run(window, fn socket ->
              Hob.Socket.start_async(socket, :save, fn -> raise "SECRET" end, on_close: :finish)
            end)

            assert_receive {:heard, :save, {:exit, {%RuntimeError{}, [_ | _]}}}, 5_000
          end)

        assert log =~ "the task :save of window :main failed"
        assert log =~ "SECRET" == shown?
      end
    end

    test "ends when it is cancelled, and so do those that wait behind it" do
      window = open!()
      save(window, 1)
      running = Process.monitor(began(1))
      for n <- 2..20, do: save(window, n)
      run(window, &Hob.Socket.cancel_async(&1, :save, :changed_my_mind))

      assert_receive {:DOWN, ^running, :process, _pid, :killed}, 5_000
      for _ <- 1..20, do: assert_receive({:heard, :save, {:exit, :changed_my_mind}}, 5_000)
      await(fn -> queues(window) == [] end)
      refute_received {:began, _later, _pid}
    end
  end

  test "of the tasks that are cancelled those that wait go first, or one of them would begin" do
    key = {make_ref(), :main, :save}
    start = fn n, tasks -> Async.start_finishing(tasks, key, task(n)) end
    tasks = Enum.reduce(1..3, %{}, start)
    [queue] = tasks |> Map.values() |> Enum.map(& &1.pid) |> Enum.uniq()
    began(1)

    # The test stands for the queue.
    in_order = tasks |> Map.values() |> Enum.sort_by(& &1.nth)
    Async.cancel(Map.new(tasks, fn {key, task} -> {key, %{task | pid: self()}} end), :save, :no)
    asked = for _ <- 1..3, do: assert_receive({:"$gen_cast", {:cancel, token}}) && token
    assert asked == in_order |> Enum.map(& &1.token) |> Enum.reverse()
    Finishing.stop(queue)
  end

  describe "tasks with one name" do
    test "run one after the other, and the window hears of each in that order" do
      window = open!()
      for n <- 1..3, do: save(window, n)
      other = save(window, :other, :other)
      go(began(:other))

      for n <- 1..3 do
        task = began(n)
        refute_received {:began, _later, _pid}
        go(task, n)
        assert_receive {:heard, :save, {:ok, ^n}}, 5_000
      end

      await_async(other)
    end

    test "go on in order when the window closes, and those of its next opening wait behind them" do
      window = open!()
      for n <- 1..2, do: save(window, n)
      first = began(1)
      assert close_window(window) == :closed
      window = open!(in: window)
      save(window, 3)

      # It waits: the queue has all three.
      assert [_queue] = queues(window)
      refute_received {:began, _later, _pid}
      go(first)

      for n <- 2..3 do
        task = began(n)
        refute_received {:began, _later, _pid}
        go(task)
      end

      assert_receive {:heard, :save, {:ok, :ok}}, 5_000
    end

    test "wait behind those of a window that crashed" do
      window = open!()
      save(window, :old)
      old = began(:old)
      capture_log(fn -> crash(window) end)
      save(window, :new)
      refute_received {:began, :new, _pid}
      go(old)
      go(began(:new))
      assert_receive {:heard, :save, {:ok, :ok}}, 5_000
      assert_received {:done, :old}
    end

    test "of two windows, or of two apps, don't wait for each other" do
      window = open!()
      save(window, :here)
      save(open!(in: window, name: :beside), :beside)
      save(open!(), :other_app)
      tasks = for label <- [:here, :beside, :other_app], do: began(label)
      # All three run at once.
      assert Enum.all?(tasks, &Process.alive?/1)
      Enum.each(tasks, &go/1)
    end
  end

  describe "quitting" do
    test "waits for the tasks, and no window opens meanwhile" do
      windows = start_windows([])
      window = open!(in: windows)
      for n <- 1..2, do: save(window, n)
      first = began(1)
      Windows.quit(windows)
      await(fn -> Windows.list(windows) == [] end)
      assert {:error, :closed} = Windows.open(windows, :late, Writer, %{test: self()})

      refute_received :quit
      go(first)
      second = began(2)
      refute_received :quit
      go(second)
      assert_receive :quit, 5_000
      assert_received {:done, 2}
    end

    test "has one limit for all of them, and the log names what wasn't done" do
      windows = start_windows(close_timeout: 200)
      window = open!(in: windows)
      for name <- [:save, :export], do: save(window, name, name)
      for n <- 1..2, do: save(window, {:late, n})
      tasks = for name <- [:save, :export], do: Process.monitor(began(name))

      log =
        capture_log(fn ->
          started = System.monotonic_time(:millisecond)
          Windows.quit(windows)
          assert_receive :quit, 5_000
          assert System.monotonic_time(:millisecond) - started >= 200
        end)

      for task <- tasks, do: assert_received({:DOWN, ^task, :process, _pid, :killed})
      assert log =~ "the task :export of window :main was ended before it was done"
      assert log =~ "the task :save of window :main was ended before it was done"
      assert log =~ "2 more with this name never began"
      refute_received {:began, {:late, _n}, _pid}
    end

    test "by a supervisor waits too" do
      {:ok, app} =
        Supervisor.start_link([{Windows, native: Hob.Test.Native}], strategy: :one_for_one)

      [{Windows, windows, _type, _modules}] = Supervisor.which_children(app)
      save(open!(in: windows), 1)
      task = began(1)
      stopping = Task.async(fn -> Supervisor.stop(app) end)
      # Its windows have ended, and it still waits.
      refute Task.yield(stopping, 100)
      go(task)
      assert Task.await(stopping) == :ok
      assert_received {:done, 1}
    end

    test "waits for a task of a Hob.Windows that has crashed since" do
      name = :"windows #{System.unique_integer([:positive])}"
      windows = start_windows(name: name)
      save(open!(in: name), 1)
      task = began(1)

      capture_log(fn ->
        Process.exit(windows, :kill)
        await(fn -> GenServer.whereis(name) not in [nil, windows] end)
      end)

      assert Process.alive?(task)
      Windows.quit(name)
      assert Windows.list(name) == []
      refute_received :quit
      go(task)
      assert_receive :quit, 5_000
    end
  end

  # A script may not have started hob's application, and an app that doesn't name it may stop later.
  @tag :unix
  @tag :tmp_dir
  test "without hob's application Quit works, and a task to finish is refused by name", %{
    tmp_dir: tmp_dir
  } do
    script = Path.join(tmp_dir, "quits.exs")

    File.write!(script, """
    defmodule Writer do
      use Hob.Window
      def render(_assigns), do: %Hob.Element{type: :div}
      def handle_async(_name, _outcome, socket), do: {:noreply, socket}
    end

    main = self()
    quit = fn -> send(main, :quit) end
    {:ok, windows} = Hob.Windows.start_link(native: Hob.Test.Native, on_quit: quit)
    Hob.Windows.quit(windows)
    receive do: (:quit -> IO.puts("quit"))

    try do
      Hob.Socket.start_async(Hob.Socket.new(Writer), :save, fn -> :ok end, on_close: :finish)
    rescue
      error -> IO.puts(Exception.message(error))
    end

    IO.puts("still there: \#{Process.alive?(windows)}")
    """)

    paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])
    args = paths ++ ["--erl", "-kernel logger_level error", script]
    {output, 0} = System.cmd(System.find_executable("elixir"), args, stderr_to_stdout: true)
    assert ["quit", refused, "still there: true"] = String.split(output, "\n", trim: true)
    assert refused =~ "needs hob's application, which isn't started"
  end

  describe "a task that doesn't finish" do
    test "ends with its window: the test can ask, and the log says it once for each name" do
      window = open!()

      search = fn window, name ->
        fun = task(name)
        run(window, &Hob.Socket.start_async(&1, name, fun))
      end

      log =
        capture_log(fn ->
          window =
            for name <- [:search, :search, :load], reduce: window do
              window ->
                search.(window, name)
                task = Process.monitor(began(name))
                assert close_window(window) == :closed
                assert_receive {:DOWN, ^task, :process, _pid, _killed}, 5_000
                assert ended_tasks(window) == [name]
                open!(in: window)
            end

          assert close_window(window) == :closed
          assert ended_tasks(window) == []
          Windows.list(window.windows)
        end)

      said = "closed while its task :search was running, so that was ended"
      assert length(String.split(log, said)) == 2
      assert log =~ "task :load was running"
      assert log =~ "on_close: :finish"
    end
  end

  test "another value for :on_close, or another option, is refused" do
    socket = Hob.Socket.new(Writer)

    for opts <- [[on_close: :wait], [close: :finish]] do
      assert_raise ArgumentError, ~r/on_close/, fn ->
        Hob.Socket.start_async(socket, :save, fn -> :ok end, opts)
      end
    end
  end

  defp await(fun, left \\ 500) do
    cond do
      fun.() -> :ok
      left == 0 -> flunk("it didn't become true")
      true -> Process.sleep(10) && await(fun, left - 1)
    end
  end
end

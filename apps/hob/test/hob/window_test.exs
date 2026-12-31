defmodule Hob.WindowTest do
  # What models wrote who had never seen hob's docs (GenericJam/hob#83), in their words where the
  # test is about words.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Hob.Socket
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Windows

  setup do
    start_supervised!({Fake, subscriber: self()})
    %{windows: start_supervised!({Windows, native: Fake})}
  end

  # A window with `body`, compiled as an app's file is.
  defp window(use_window, body \\ "def render(_assigns), do: nil") do
    name = "Hob.WindowTest.Written#{System.unique_integer([:positive])}"

    [{module, _beam}] =
      Code.compile_string("defmodule #{name} do\n#{use_window}\n#{body}\nend", "lib/window.ex")

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    module
  end

  # What stops the compiler, without its report on the terminal.
  defp mistake(use_window, body \\ "def render(_assigns), do: nil"),
    do: catch_error(window(use_window, body))

  defp options(id), do: Fake.windows()[id].options

  describe "options after use Hob.Window" do
    test "are the window's, and what it is opened with wins", %{windows: windows} do
      # claude-sonnet-5.6
      module = window(~S(use Hob.Window, title: "To-do", size: {480, 600}))

      {:ok, id, _pid} = Windows.open(windows, :main, module)
      assert %{title: "To-do", size: {480, 600}, resizable: true} = options(id)

      {:ok, id, _pid} = Windows.open(windows, :other, module, %{}, title: "Other", size: nil)
      assert %{title: "Other", size: nil} = options(id)

      open = &{:noreply, Socket.open_window(&1, :third, module, %{}, title: "Third")}
      {:ok, _id, pid} = Windows.open(windows, :opener, Scripted)
      send(pid, {:run, open})
      assert_eventually_open(windows, :third, &assert(%{title: "Third", size: {480, 600}} = &1))
    end

    test "can come from the module", %{windows: windows} do
      module = window(~S(@size {300, 200}; use Hob.Window, size: @size, title: "A" <> "B"))
      {:ok, id, _pid} = Windows.open(windows, :main, module)
      assert %{title: "AB", size: {300, 200}} = options(id)
    end

    test "that don't exist stop the compiler, with the right ones named" do
      # claude-opus-5.6, gpt-6.3-astra
      error = mistake(~S(use Hob.Window, title: "To-do", width: 480, height: 600))
      assert %ArgumentError{message: message} = error
      assert message =~ "[:width, :height]"
      assert message =~ "[:title, :size, :min_size, :resizable, :chrome"
      assert message =~ "size: {480, 600}"

      assert %ArgumentError{} = mistake("use Hob.Window, size: 480")
      assert %ArgumentError{} = mistake("use Hob.Window, :title")
    end
  end

  test "options where the arguments belong are refused, and the message says where they go", %{
    windows: windows
  } do
    # claude-haiku-5.5: Hob.Windows.open(:main, Todo.MainWindow, title: "To-do", size: {480, 600}).
    # With the coordinator before it, the options are where the arguments belong.
    socket = Socket.new(Scripted)

    for open <- [
          &Windows.open(windows, :main, Scripted, &1),
          &Windows.open(windows, :main, Scripted, &1, title: "To-do"),
          &Socket.open_window(socket, :main, Scripted, &1),
          &Socket.open_window(socket, :main, Scripted, &1, title: "To-do")
        ],
        args <- [[title: "SECRET", size: {480, 600}], [], ["SECRET"], nil] do
      error = assert_raise ArgumentError, fn -> open.(args) end
      assert error.message =~ "arguments are a map"
      assert error.message =~ "%{title: ...}"
      assert error.message =~ "use Hob.Window"
      refute error.message =~ "SECRET"
    end

    assert Windows.list(windows) == []
  end

  test "a window calls Hob.Socket's functions by their names", %{windows: windows} do
    module =
      window("use Hob.Window", ~S'''
      def mount(args, _session, socket) do
        {:ok, assign(socket, tasks: [], next_id: 1, draft: "", to: args.to)}
      end

      def render(assigns), do: assigns.draft

      # gpt-6.3-astra and others
      def handle_info({:change, :draft, value}, socket) do
        {:noreply, assign(socket, draft: value)}
      end

      def handle_info(:rest, socket) do
        {:noreply,
         socket
         |> assign(:filter, "all")
         |> update(:next_id, &(&1 + 1))
         |> assign_new(:status, fn -> :new end)
         |> start_async(:export, fn -> :written end)
         |> cancel_async(:other)
         |> cancel_async(:other, :reason)
         |> open_window(:a, __MODULE__, %{to: nil})
         |> open_window(:a, __MODULE__, %{to: nil}, title: "A")
         |> focus_window(:a)
         |> close_window(:nobody)}
      end

      def handle_info(:close, socket), do: {:noreply, close_window(socket)}

      def handle_async(:export, {:ok, result}, socket) do
        send(socket.assigns.to, {:exported, result, socket.assigns})
        {:noreply, socket}
      end
      ''')

    {:ok, id, pid} = Windows.open(windows, :main, module, %{to: self()})
    Fake.push(id, {:change, :draft, "Milk"})
    assert_receive {:hob_fake, :update, ^id, %{tree: "Milk"}, _count}
    send(pid, :rest)
    assert_receive {:exported, :written, assigns}
    assert %{draft: "Milk", filter: "all", next_id: 2, status: :new} = assigns

    ref = Process.monitor(pid)
    send(pid, :close)
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
  end

  test "a tuple names a window", %{windows: windows} do
    # gpt-6.2-sol, claude-opus-4.8 and others: Hob.Windows.open({:details, id}, ...)
    {:ok, one, pid} = Windows.open(windows, {:details, 1}, Scripted)
    {:ok, two, _pid} = Windows.open(windows, {:details, 2}, Scripted)
    assert one != two
    assert {:ok, ^one, ^pid} = Windows.open(windows, {:details, 1}, Scripted)
    assert Windows.whereis(windows, {:details, 1}) == pid
    assert Enum.map(Windows.list(windows), & &1.name) == [{:details, 1}, {:details, 2}]
    assert Windows.focus(windows, {:details, 2}) == :ok
    assert Windows.close(windows, {:details, 1}) == :ok
    assert Windows.whereis(windows, {:details, 1}) == nil
  end

  describe "a callback that is never called" do
    test "handle_event/3 stops the compiler and shows the right form" do
      # claude-sonnet-5.6
      error =
        mistake("use Hob.Window", """
        def render(_assigns), do: nil

        @impl true
        def handle_event("toggle", %{"id" => id}, socket) do
          {:noreply, assign(socket, id: id)}
        end
        """)

      assert %CompileError{file: file, line: 6} = error
      assert file =~ "lib/window.ex"
      assert Exception.message(error) =~ "def handle_info({:click, :save, _info}, socket)"
    end

    test "so do the others an author may bring along" do
      for {head, instead} <- [
            {"handle_call(:tasks, _from, socket), do: {:reply, [], socket}", "handle_info/2"},
            {"handle_cast(:tasks, socket), do: {:noreply, socket}", "handle_info/2"},
            {"handle_continue(:load, socket), do: {:noreply, socket}", "send(self(), :load)"},
            {"handle_params(_params, _uri, socket), do: {:noreply, socket}", "mount"},
            {"handle_window_event(\"close\", _payload, assigns), do: {:close, assigns}",
             "handle_close/1"}
          ] do
        error = mistake("use Hob.Window", "def render(_assigns), do: nil\ndef #{head}")
        assert %CompileError{line: 4} = error
        assert Exception.message(error) =~ instead
      end
    end

    test "a private function may have the name" do
      assert window("use Hob.Window", """
             def render(_assigns), do: nil

             def handle_info({:click, tag, info}, socket),
               do: {:noreply, handle_event(tag, info, socket)}

             defp handle_event(_tag, _info, socket), do: socket
             """)
    end
  end

  describe "what went wrong" do
    defp secretive, do: "/home/alice/secret plans.txt"

    # Everything that says why, for a window named after a path: `{what open/5 returned, log}`.
    defp failures(opts) do
      stop_supervised!(Windows)
      windows = start_supervised!({Windows, [native: Fake, max_restarts: 1] ++ opts})
      name = {:note, secretive()}
      path = secretive()

      results = [
        Windows.open(windows, name, Scripted, %{mount: fn _, _ -> raise "no file #{path}" end}),
        Windows.open(windows, name, Scripted, %{mount: fn _, _ -> {:error, "no file #{path}"} end})
      ]

      log =
        capture_log(fn ->
          {:ok, id, pid} = Windows.open(windows, name, Scripted)
          Fake.fail_next(id, :focus, "no display for #{path}")
          Windows.focus(windows, name)

          send(pid, {:run, fn _socket -> raise "can't save #{path}" end})
          send(pid, {:run, fn _socket -> throw({:thrown, path}) end})
          task = fn -> raise "can't export #{path}" end
          send(pid, {:run, &Socket.start_async(&1, :export, task)})

          open =
            &Socket.open_window(&1, {:other, path}, Scripted, %{mount: fn _, _ -> raise path end})

          send(pid, {:run, open})
          catch_exit(GenServer.call(pid, :what, 200))

          ref = Process.monitor(pid)
          Process.exit(pid, {:gone, path})
          Process.exit(pid, :kill)
          assert_receive {:DOWN, ^ref, _, _, _}
          assert_eventually_open(windows, name, & &1)
        end)

      {results, log}
    end

    test "is said outside production" do
      {[raised, returned], log} = failures([])
      path = secretive()

      message = "no file #{path}"
      assert {:error, {%RuntimeError{message: ^message}, [_ | _]}} = raised
      assert returned == {:error, message}

      for reason <- ["no display for", "can't save", "can't export"],
          do: assert(log =~ "#{reason} #{path}")

      assert log =~ inspect({:thrown, path})
      assert log =~ inspect({:note, path})
      assert log =~ "#{inspect({:other, path})} (#{inspect(Scripted)}) did not open"
      refute log =~ "withheld"
    end

    test "is not said in production, and neither is a window's name" do
      {results, log} = failures(dev_warnings: false)
      assert [{:error, {_exception, [_ | _]}}, {:error, :redacted}] = results
      refute inspect(results, limit: :infinity) =~ "secret plans"
      refute log =~ "secret plans"
      assert log =~ "{:note, :redacted}"
      assert log =~ "{:other, :redacted}"
      assert log =~ "RuntimeError (message withheld"
    end

    test "names no window in what OTP prints, nor when the native side fails" do
      stop_supervised!(Windows)
      windows = start_supervised!({Windows, native: Fake, dev_warnings: false})
      {:ok, id, pid} = Windows.open(windows, {:note, secretive()}, Scripted)

      for process <- [windows, pid] do
        status = inspect(:sys.get_status(process), limit: :infinity)
        assert status =~ "{:note, :redacted}"
        refute status =~ "secret plans"
      end

      log =
        capture_log(fn ->
          Fake.fail(id, :update, :busy)
          send(pid, {:change, :text, "a"})
          # It tries for about three seconds.
          wait_until(fn -> :sys.get_state(pid).gave_up? end)
          Fake.fail(id, :close, :busy)
          Windows.close(windows, id)
        end)

      assert log =~ "window {:note, :redacted} (#{id}) could not be updated"
      assert log =~ "window {:note, :redacted} (#{id}) did not close"
      refute log =~ "secret plans"
    end
  end

  defp wait_until(fun) do
    unless fun.() do
      Process.sleep(5)
      wait_until(fun)
    end
  end

  defp assert_eventually_open(windows, name, check) do
    case Windows.list(windows) |> Enum.find(&(&1.name == name)) do
      %{status: :ok, id: id} ->
        check.(options(id))

      _not_yet ->
        Process.sleep(5)
        assert_eventually_open(windows, name, check)
    end
  end
end

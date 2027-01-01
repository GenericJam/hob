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
      def mount(args, socket) do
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
    assert_receive {:hob_fake, :update, ^id, %{tree: %{children: ["Milk"]}}, _count}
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
            {"mount(_args, _session, socket), do: {:ok, socket}", "def mount(args, socket)"},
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

    test "one that another behaviour of the module declares is that one's" do
      Code.compile_string("""
      defmodule Hob.WindowTest.Events do
        @callback handle_event(term(), term(), term()) :: term()
      end
      """)

      assert window("use Hob.Window\n@behaviour Hob.WindowTest.Events", """
             @impl Hob.Window
             def render(_assigns), do: nil

             @impl Hob.WindowTest.Events
             def handle_event(_name, _payload, state), do: state
             """)

      # A window is no GenServer of the author's, whatever the module says.
      error =
        mistake("use Hob.Window\nuse GenServer", """
        def render(_assigns), do: nil
        def init(state), do: {:ok, state}
        def handle_call(:ping, _from, state), do: {:reply, :pong, state}
        """)

      assert %CompileError{} = error
      assert Exception.message(error) =~ "a Hob.Window has no handle_call/3"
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

      {results, not_opened} =
        with_log(fn ->
          for mount <- [
                fn _ -> raise "no file #{path}" end,
                fn _ -> {:error, "no file #{path}"} end
              ],
              do: Windows.open(windows, name, Scripted, %{mount: mount})
        end)

      # In a release the caller has the reason, and may say it as it likes.
      assert String.contains?(not_opened, "did not open") == (opts[:dev_warnings] != false)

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
            &Socket.open_window(&1, {:other, path}, Scripted, %{mount: fn _ -> raise path end})

          send(pid, {:run, open})
          catch_exit(GenServer.call(pid, :what, 200))

          ref = Process.monitor(pid)
          Process.exit(pid, {:gone, path})
          Process.exit(pid, :kill)
          assert_receive {:DOWN, ^ref, _, _, _}
          assert_eventually_open(windows, name, & &1)
        end)

      {results, not_opened <> log}
    end

    # As mount/2.
    defp ways_to_fail do
      path = secretive()
      raising = &fn _socket -> raise(&1) end
      returning = &fn _socket -> &1 end
      throwing = &fn _socket -> throw(&1) end
      exiting = &fn _socket -> exit(&1) end

      [
        raising.(path),
        raising.(%KeyError{key: path, term: %{}}),
        raising.(%Hob.Element.RefusedError{message: "phx-scroll on a div"}),
        raising.(
          Hob.Template.MissingAssignError.exception(name: :titel, assigns: %{title: path})
        ),
        fn _ -> :erlang.error({:badmatch, path}) end,
        fn _ -> String.to_integer(path) end,
        fn _ -> :erlang.raise(:error, :function_clause, [{Mod, :fun, [path], []}]) end,
        returning.({:error, path}),
        returning.({:error, :no_file}),
        returning.({:error, {:enoent, path, :read}}),
        returning.({:error, {:bad_return_value, {:odd, :atom, path}}}),
        returning.({:error, %RuntimeError{message: path}}),
        returning.(path),
        throwing.(path),
        throwing.(:mount),
        throwing.(:other),
        throwing.({:bail, :atom, path}),
        exiting.({:boom, :atom, path}),
        exiting.({:noproc, {GenServer, :call, [self(), path]}}),
        exiting.({{%RuntimeError{message: path}, []}, {GenServer, :call, [path]}}),
        exiting.({:shutdown, path}),
        exiting.({{:bad_return_value, :atom}, {GenServer, :call, [path]}})
      ]
    end

    test "comes back from open/5 in the same shape in production, so what a test matches is right" do
      for mount <- ways_to_fail() do
        [development, production] =
          for shown? <- [true, false] do
            stop_supervised!(Windows)
            windows = start_supervised!({Windows, native: Fake, dev_warnings: shown?})

            {result, log} =
              with_log(fn -> Windows.open(windows, :main, Scripted, %{mount: mount}) end)

            assert {:error, _reason} = result
            unless shown?, do: refute(log <> inspect(result, limit: :infinity) =~ "secret plans")
            result
          end

        # The one difference is an exception's message.
        assert without_messages(development) == production
      end
    end

    test "comes to terminate/2 in the same shape too" do
      test = self()

      reasons =
        for shown? <- [true, false] do
          stop_supervised!(Windows)
          windows = start_supervised!({Windows, native: Fake, dev_warnings: shown?})
          terminate = fn reason, _socket -> send(test, {:ended, shown?, reason}) end

          capture_log(fn ->
            {:ok, id, _pid} = Windows.open(windows, :main, Scripted, %{terminate: terminate})
            Fake.fail_next(id, :drain, {:failed, secretive()})
            Fake.push(id, {:change, :text, "a"})
            # The window opened again ends too, when its coordinator is stopped.
            assert_receive {:ended, ^shown?, reason}, 5_000
            send(test, {:reason, reason})
          end)

          assert_received {:reason, reason}
          reason
        end

      assert reasons == List.duplicate({:drain_failed, {:failed, :redacted}}, 2)
    end

    defp without_messages({:error, reason}), do: {:error, without_messages(reason)}

    defp without_messages(%Hob.Window.CrashReport.RedactedError{} = error),
      do: %{error | message: nil}

    defp without_messages({inner, rest}), do: {without_messages(inner), rest}
    defp without_messages(reason), do: reason

    test "is said by a native side that can't be followed, but not in production" do
      reason = {:bad_display, secretive()}
      Process.flag(:trap_exit, true)

      {result, log} = with_log(fn -> start_unfollowed(reason, true) end)
      assert result == {:error, {:bad_display, :redacted}}
      assert log =~ "secret plans"

      {result, log} = with_log(fn -> start_unfollowed(reason, false) end)
      assert result == {:error, {:bad_display, :redacted}}
      refute log =~ "secret plans"

      # Nothing to add to that one.
      assert with_log(fn -> start_unfollowed(:already_followed, true) end) ==
               {{:error, :already_followed}, ""}
    end

    defmodule Unfollowed do
      def follow_focus(_pid), do: {:error, :persistent_term.get(__MODULE__)}
    end

    defp start_unfollowed(reason, shown?) do
      :persistent_term.put(Unfollowed, reason)
      on_exit(fn -> :persistent_term.erase(Unfollowed) end)
      Windows.start_link(native: Unfollowed, dev_warnings: shown?)
    end

    test "is said outside production" do
      {[raised, returned], log} = failures([])
      path = secretive()

      message = "no file #{path}"
      assert {:error, {%{exception: RuntimeError, message: ^message}, [_ | _]}} = raised
      assert returned == {:error, :redacted}

      for reason <- ["no file", "no display for", "can't save", "can't export"],
          do: assert(log =~ "#{reason} #{path}")

      assert log =~ inspect({:thrown, path})
      assert log =~ inspect({:note, path})

      assert log =~
               ~r/window #{Regex.escape(inspect({:other, path}))} \(\d+, #{inspect(Scripted)}\) did not open/

      assert log =~ ~r/window #{Regex.escape(inspect({:note, path}))} \(\d+\) was sent a call/
      refute log =~ "withheld"
    end

    test "is not said in production, and neither is a window's name" do
      {results, log} = failures(dev_warnings: false)
      assert [{:error, {_exception, [_ | _]}}, {:error, :redacted}] = results
      refute inspect(results, limit: :infinity) =~ "secret plans"
      refute log =~ "secret plans"
      assert log =~ "{:note, :redacted}"
      # Names that look the same then need the ID.
      assert log =~ ~r/{:other, :redacted} \(\d+, #{inspect(Scripted)}\) did not open/
      assert log =~ ~r/{:note, :redacted} \(\d+\) was sent a call/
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

  describe "dev_warnings" do
    test "that isn't a boolean raises" do
      for value <- [nil, "true", :yes, 1] do
        error =
          assert_raise ArgumentError, fn ->
            Windows.start_link(native: Fake, dev_warnings: value)
          end

        assert error.message =~ ":dev_warnings must be a boolean"
      end

      on_exit(fn -> Application.delete_env(:hob, :dev_warnings) end)
      Application.put_env(:hob, :dev_warnings, "true")
      Process.flag(:trap_exit, true)
      stop_supervised!(Windows)

      capture_log(fn ->
        assert {:error, {%ArgumentError{}, _stacktrace}} = Windows.start_link(native: Fake)
      end)
    end

    @tag :unix
    test "are off where Mix can be loaded but isn't running" do
      code = """
      alias Hob.TestSupport.FakeNative
      true = Code.ensure_loaded?(Mix)
      {:ok, _} = FakeNative.start_link(subscriber: self())
      {:ok, windows} = Hob.Windows.start_link(native: FakeNative)
      IO.write("dev_warnings: \#{:sys.get_state(windows).dev_warnings}")
      """

      lib = Path.join(Mix.Project.build_path(), "lib")

      assert {"dev_warnings: false", 0} =
               System.cmd("elixir", ["-e", code],
                 env: [{"ERL_LIBS", lib}],
                 stderr_to_stdout: true
               )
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

defmodule Hob.WindowsTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  import ExUnit.CaptureLog

  alias Hob.Socket
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.Gate
  alias Hob.TestSupport.TestWindows.Forwarding
  alias Hob.TestSupport.TestWindows.Minimal
  alias Hob.TestSupport.TestWindows.Recorded
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.TestSupport.WindowGenerators
  alias Hob.TestSupport.WindowHistory
  alias Hob.Window.Options
  alias Hob.Windows

  @moduletag :capture_log

  setup do
    start_supervised!({Fake, subscriber: self()})
    %{windows: start_supervised!({Windows, native: Fake, session: %{user: :alice}})}
  end

  describe "light and dark" do
    test "the app follows the system unless it says otherwise", %{windows: windows} do
      assert {:system, colors} = Fake.theme()
      assert Hob.Theme.none?(colors)
      assert Windows.appearance(windows) == %{chosen: :system, drawn: :light}

      assert Windows.set_appearance(windows, :dark) == :ok
      assert {:dark, ^colors} = Fake.theme()
      assert Windows.appearance(windows) == %{chosen: :dark, drawn: :dark}
    end

    test "the app's choice and colours are there before a window, and stay with a change" do
      stop_supervised!(Windows)
      opts = [native: Fake, appearance: :dark, theme_colors: %{dark: %{primary: 0x2DD4BF}}]
      windows = start_supervised!({Windows, opts})
      assert {:dark, %{dark: %{colors: [{"primary", 0x2DD4BF}]}} = colors} = Fake.theme()

      :ok = Windows.set_appearance(windows, :system)
      assert Fake.theme() == {:system, colors}
    end

    test "a wrong value is refused by its name", %{windows: windows} do
      message = "the appearance must be :system, :light or :dark, got: :drak"

      assert_raise ArgumentError, message, fn ->
        Windows.start_link(native: Fake, appearance: :drak)
      end

      assert_raise ArgumentError, message, fn -> Windows.set_appearance(windows, :drak) end

      assert_raise ArgumentError, ~r/^theme_colors: dark: unknown colour :primry/, fn ->
        Windows.start_link(native: Fake, theme_colors: %{dark: %{primry: 1}})
      end

      assert {:system, _colors} = Fake.theme()
    end
  end

  describe "an observer" do
    test "is told of every step, what was in it and how the window is after", %{windows: windows} do
      {:ok, a, pid} = Windows.open(windows, :a, Scripted, %{count: 1})
      Windows.observe(windows, self())
      Windows.observe(windows, self())
      assert_receive {:hob_window, ^a, ^pid, {:step, %{events: [], assigns: %{count: 1}}}}

      {:ok, b, _pid} = Windows.open(windows, :b, Scripted, %{count: 5})
      assert_receive {:hob_window, ^b, _pid, {:step, %{events: [], tree: %{count: 5}}}}
      forget_steps(windows)

      events = [{:change, :count, 2}, {:change, :count, 3}]
      :ok = Fake.inject_on_next_drain(a, events)
      Fake.push(a, {:change, :count, 0})
      assert_receive {:hob_window, ^a, _, {:step, %{events: [{:change, :count, 0}]}}}

      assert_receive {:hob_window, ^a, _, {:step, %{events: ^events, tree: %{count: 3}} = step}}
      assert step.assigns == %{count: 3}
      # A Mac always has the app's own menu.
      own = if match?({:unix, :darwin}, :os.type()), do: ["App"], else: []
      assert Enum.map(step.menus, & &1.label) == own

      send(pid, {:run, &Socket.assign(&1, :count, 4)})
      assert_receive {:hob_window, ^a, _, {:step, %{events: [], assigns: %{count: 4}}}}
      refute_received {:hob_window, _id, _pid, _what}
    end

    test "is told what failed before the step it was in", %{windows: windows} do
      Windows.observe(windows, self())
      {:ok, id, _pid} = Windows.open(windows, :a, Scripted, %{count: 1})
      forget_steps(windows)

      Fake.click(id, :unknown_tag)
      assert_receive {:hob_window, ^id, _, first}
      assert {:unhandled, {:click, :unknown_tag, %{modifiers: []}}} = first
      assert_receive {:hob_window, ^id, _, {:step, %{assigns: %{count: 1}}}}

      Fake.click(id, fn _socket -> raise "SECRET" end)
      assert_receive {:hob_window, ^id, _, {:failed, :handle_info, [{:click, _, _}], failure}}
      assert {:error, %RuntimeError{message: "SECRET"}, [_ | _]} = failure
      assert_receive {:hob_window, ^id, _, {:step, _step}}

      Fake.click(id, fn _socket -> :nothing end)
      assert_receive {:hob_window, ^id, _, {:failed, :handle_info, _args, failure}}
      assert failure == {:bad_return_value, :nothing}
      assert_receive {:hob_window, ^id, _, {:step, _step}}

      Fake.click(id, &Socket.assign(&1, :render, fn _assigns -> throw(:no) end))
      assert_receive {:hob_window, ^id, _, {:failed, :render, [], {:throw, :no, _stacktrace}}}
      assert_receive {:hob_window, ^id, _, {:step, %{assigns: assigns}}}
      assert assigns == %{count: 1}

      {:error, _reason} = Windows.open(windows, :b, Scripted, %{mount: fn _, _ -> exit(:no) end})
      assert_receive {:hob_window, _id, _, {:failed, :open, [], {:exit, :no, _stacktrace}}}
    end

    test "hears of the step that closes a window, without what came after", %{windows: windows} do
      Windows.observe(windows, self())
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      forget_steps(windows)
      close = {:click, &Socket.close_window/1, %{modifiers: []}}
      :ok = :sys.suspend(pid)
      for event <- [{:change, :count, 1}, close, {:change, :count, 2}], do: Fake.push(id, event)
      :ok = :sys.resume(pid)
      assert_receive {:hob_window, ^id, _, {:step, %{events: events, assigns: %{count: 1}}}}
      assert events == [{:change, :count, 1}, close]
    end

    test "that has ended is forgotten", %{windows: windows} do
      test = self()

      observer =
        spawn(fn ->
          receive do: ({:hob_window, _, _, _} -> send(test, :told))
        end)

      Windows.observe(windows, observer)
      monitor = Process.monitor(observer)
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      assert_receive :told
      assert_receive {:DOWN, ^monitor, :process, ^observer, _reason}
      Fake.click(id, :info)
      assert %{observers: []} = :sys.get_state(windows)
      assert %{observers: []} = :sys.get_state(pid)
    end

    # A window that opens gets the focus, which is a step too.
    defp forget_steps(windows) do
      Windows.list(windows)
      flush_steps()
    end

    defp flush_steps do
      receive do
        {:hob_window, _id, _pid, {:step, _step}} -> flush_steps()
      after
        0 -> :ok
      end
    end
  end

  describe "opening" do
    test "a window that is open already is focused, not mounted again", %{windows: windows} do
      {:ok, a, pid} = Windows.open(windows, :a, Scripted, %{count: 1})
      {:ok, _b, _pid} = Windows.open(windows, :b, Scripted)
      assert focused(windows) == :b

      assert Windows.open(windows, :a, Minimal, %{count: 2}) == {:ok, a, pid}
      assert focused(windows) == :a
      assert state(windows, :a).assigns == %{count: 1}
    end

    test "a window stuck in mount/3 holds up no other", %{windows: windows} do
      {:ok, _id, _pid} = Windows.open(windows, :other, Scripted)
      test = self()

      opening =
        Task.async(fn ->
          Windows.open(windows, :stuck, Scripted, %{
            mount: fn _, socket -> {:ok, block(test, socket)} end
          })
        end)

      assert_receive {:blocked, pid}

      assert {:ok, _id, _pid} = Windows.open(windows, :third, Scripted)
      assert Windows.close(windows, :other) == :ok
      assert %{status: :opening, pid: ^pid, assigns: nil} = state(windows, :stuck)
      assert focused(windows) == :third
      assert Windows.focus(windows, :stuck) == :ok
      assert focused(windows) == :third

      send(pid, :go)
      assert {:ok, _id, ^pid} = Task.await(opening)
      assert %{status: :ok, focused: true} = state(windows, :stuck)
    end

    test "mount/3 can ask about other windows without waiting for itself", %{windows: windows} do
      {:ok, _id, _pid} = Windows.open(windows, :first, Scripted)

      mount = fn _session, socket ->
        {:ok, Socket.assign(socket, :others, Enum.map(Windows.list(windows), & &1.name))}
      end

      {:ok, _id, _pid} = Windows.open(windows, :second, Scripted, %{mount: mount})
      assert state(windows, :second).assigns.others == [:first, :second]
    end

    test "fails with the reason, and the name is free again", %{windows: windows} do
      assert {:error, :no_file} =
               Windows.open(windows, :a, Scripted, %{mount: fn _, _ -> {:error, :no_file} end})

      assert {:error, {%{exception: ArgumentError}, _stacktrace}} =
               Windows.open(windows, :a, Scripted, %{mount: fn _, _ -> raise ArgumentError end})

      assert {:error, {:bad_return_value, :mount}} =
               Windows.open(windows, :a, Scripted, %{mount: fn _, socket -> socket end})

      assert {:error, {%{exception: KeyError}, _stacktrace}} =
               Windows.open(windows, :a, Scripted, %{render: & &1.missing})

      assert {:error, {%{exception: UndefinedFunctionError}, _stacktrace}} =
               Windows.open(windows, :a, NoSuchWindow)

      refute_received {:hob_fake, :open, _id, _frame, _drained}
      assert Windows.list(windows) == []
      assert {:ok, _id, _pid} = Windows.open(windows, :a, Scripted)
    end

    test "a window that closes itself in mount/3 is never shown", %{windows: windows} do
      test = self()

      mount = fn _session, socket ->
        {:ok, socket |> Socket.open_window(:instead, Scripted) |> Socket.close_window()}
      end

      args = %{mount: mount, terminate: fn _reason, _socket -> send(test, :terminated) end}
      assert Windows.open(windows, :a, Scripted, args) == {:error, :closed}
      refute_received :terminated
      assert_receive {:hob_fake, :open, id, _frame, 0}
      assert [%{id: ^id, name: :instead}] = Windows.list(windows)
      assert Map.keys(Fake.windows()) == [id]
    end

    test "arguments that make no sense are refused and harm nobody", %{windows: windows} do
      assert Windows.open(windows, nil, Scripted) == {:error, :invalid_name}
      assert Windows.open(windows, :self, Scripted) == {:error, :invalid_name}
      assert Windows.open(windows, "", Scripted) == {:error, :invalid_name}
      # It would be taken for a window's ID.
      assert Windows.open(windows, 7, Scripted) == {:error, :invalid_name}
      assert Windows.open(windows, :a, "Scripted") == {:error, :invalid_module}

      for opts <- [[:no], [size: {0, 1}], [commands: []]] do
        assert_raise ArgumentError, fn -> Windows.open(windows, :a, Scripted, %{}, opts) end
      end

      for opts <- [[timeout: -1], [timeout: 0x100000000], [force: nil], [force: :yes]] do
        assert_raise ArgumentError, fn -> Windows.close(windows, :a, opts) end
      end

      assert catch_exit(GenServer.call(windows, {:unknown, "SECRET"}, 20))
      GenServer.cast(windows, {:unknown, "SECRET"})
      send(windows, {:unknown, "SECRET"})
      assert Windows.list(windows) == []
      assert Process.alive?(windows)
    end

    test "a process killed in its first mount/3 is an error, not a crash to repair", %{
      windows: windows
    } do
      test = self()
      mount = fn _session, socket -> {:ok, block(test, socket)} end
      opening = Task.async(fn -> Windows.open(windows, :a, Scripted, %{mount: mount}) end)
      assert_receive {:blocked, pid}
      Process.exit(pid, :kill)
      assert Task.await(opening) == {:error, :killed}
      assert Windows.list(windows) == []
    end

    test "opens of a name that is being opened wait, and take their turn if it fails", %{
      windows: windows
    } do
      test = self()
      fail = fn _session, socket -> block(test, socket) && {:error, :failed} end
      first = Task.async(fn -> Windows.open(windows, :a, Scripted, %{mount: fail}) end)
      assert_receive {:blocked, pid}

      # Sent in this order by one process, so they are waiting in this order.
      second = :gen_server.send_request(windows, open_request(:a, %{version: 2}))
      third = :gen_server.send_request(windows, open_request(:a, %{version: 3}))
      assert Windows.whereis(windows, :a) == pid

      send(pid, :go)
      assert Task.await(first) == {:error, :failed}
      assert {:reply, {:ok, id, new}} = :gen_server.receive_response(second, 1_000)
      assert {:reply, {:ok, ^id, ^new}} = :gen_server.receive_response(third, 1_000)
      assert state(windows, :a).assigns == %{version: 2}
    end

    test "a native window that opened although open/4 failed is closed", %{windows: windows} do
      Fake.exit_after_next_open(:timeout)
      assert {:error, :timeout} = Windows.open(windows, :a, Scripted)

      assert [%{open?: false}] = Map.values(Fake.windows())
      assert Windows.list(windows) == []
    end

    test "the fake keeps the contract: no window for a process that is dead" do
      pid = spawn(fn -> :ok end)
      monitor = Process.monitor(pid)
      assert_receive {:DOWN, ^monitor, :process, ^pid, _reason}

      assert {:error, _reason} =
               Fake.open(
                 1,
                 Map.delete(Options.new!([]), :remember),
                 %{tree: nil, menus: [], shortcuts: []},
                 pid
               )

      assert Fake.windows() == %{}
    end

    test "options that don't exist are refused, and no value is quoted" do
      secret = "SECRET"
      native = [native: Fake]

      calls = [
        fn -> Windows.start_link(native ++ [max_restart: secret]) end,
        fn -> Windows.start_link(session: secret) end,
        fn -> Windows.start_link(native ++ [close_timeout: secret]) end,
        fn -> Windows.child_spec(native ++ [max_restart: secret]) end,
        fn -> Windows.close(:nobody, :a, forc: secret) end,
        fn -> Windows.close(:nobody, :a, force: secret) end,
        fn -> Windows.close(:nobody, :a, timeout: secret) end,
        fn -> Windows.list(:nobody, timeout: secret) end,
        fn -> Windows.list(:nobody, time: secret) end
      ]

      for call <- calls do
        error = assert_raise ArgumentError, call
        refute error.message =~ secret
      end
    end

    test "list/2 can wait for a busy window as long as it takes", %{windows: windows} do
      {:ok, _id, pid} = Windows.open(windows, :a, Scripted, %{count: 1})
      test = self()
      send(pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^pid}
      listing = Task.async(fn -> Windows.list(windows, timeout: :infinity) end)
      assert Task.yield(listing, 20) == nil
      send(pid, :go)
      assert [%{status: :ok, assigns: %{count: 1}}] = Task.await(listing)
    end

    test "a new coordinator never uses an ID again", %{windows: windows} do
      {:ok, old, _pid} = Windows.open(windows, :a, Scripted)
      stop_supervised!(Windows)
      windows = start_supervised!({Windows, native: Fake})
      {:ok, new, _pid} = Windows.open(windows, :a, Scripted)
      assert new != old
    end
  end

  describe "the UI scale" do
    test "is the system's text size, or the app's own number", %{windows: windows} do
      assert_received {:hob_fake, :ui_scale, :system}
      assert :ok = Windows.set_ui_scale(windows, 2)
      assert_received {:hob_fake, :ui_scale, 2.0}
      assert :ok = Windows.set_ui_scale(windows, :system)
      assert_received {:hob_fake, :ui_scale, :system}

      for wrong <- [0, -1, 1.0e-50, 0.2, 8.1, 150, "1", nil] do
        assert_raise ArgumentError, ~r/from 0.25 to 8, .* 150 times/, fn ->
          Windows.set_ui_scale(windows, wrong)
        end
      end
    end

    test "can be given as the coordinator starts" do
      stop_supervised!(Windows)
      start_supervised!({Windows, native: Fake, ui_scale: 1.25})
      assert_received {:hob_fake, :ui_scale, 1.25}

      assert_raise ArgumentError, ~r/UI scale/, fn ->
        Windows.start_link(native: Fake, ui_scale: 0)
      end
    end
  end

  describe "called from a window about itself" do
    test "open/5 and close/3 say so instead of waiting for it", %{windows: windows} do
      ask = fn _session, socket ->
        {:ok, Socket.assign(socket, :opened, Windows.open(windows, :a, Scripted))}
      end

      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{mount: ask})
      assert state(windows, :a).assigns.opened == {:error, :own_window}

      Fake.click(id, &Socket.assign(&1, :closed, Windows.close(windows, :a)))
      assert_receive {:hob_fake, :update, ^id, %{tree: %{closed: {:error, :own_window}}}, 1}

      # Once it is open there is nothing to wait for.
      Fake.click(id, &Socket.assign(&1, :opened, Windows.open(windows, :a, Scripted)))
      assert_receive {:hob_fake, :update, ^id, %{tree: %{opened: {:ok, ^id, ^pid}}}, 2}
    end

    test "list/2 lists it as busy, at once", %{windows: windows} do
      {:ok, id, _pid} = Windows.open(windows, :a, Scripted)
      list = fn socket -> Socket.assign(socket, :list, Windows.list(windows, timeout: 60_000)) end
      Fake.click(id, list)
      assert_receive {:hob_fake, :update, ^id, %{tree: %{list: [%{status: :busy, id: ^id}]}}, 1}
    end
  end

  describe "the native focus" do
    test "is asked for by an open, also of a window that is open, and by focus/2", %{
      windows: windows
    } do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      assert_receive {:hob_fake, :focus, ^a}
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted)
      assert_receive {:hob_fake, :focus, ^b}
      {:ok, ^a, _pid} = Windows.open(windows, :a, Scripted)
      assert_receive {:hob_fake, :focus, ^a}
      :ok = Windows.focus(windows, :b)
      assert_receive {:hob_fake, :focus, ^b}
      # It may have lost it to another app, which nothing here would know.
      :ok = Windows.focus(windows, :b)
      assert_receive {:hob_fake, :focus, ^b}
    end

    test "waits for a window that is opening, and goes to the last one asked for", %{
      windows: windows
    } do
      test = self()
      mount = fn _session, socket -> {:ok, block(test, socket)} end

      for {last, name} <- [{:slow, "first"}, {:quick, "second"}] do
        {:ok, quick, _pid} = Windows.open(windows, :quick, Scripted)
        assert_receive {:hob_fake, :focus, ^quick}
        opening = Task.async(fn -> Windows.open(windows, name, Scripted, %{mount: mount}) end)
        assert_receive {:blocked, pid}
        :ok = Windows.focus(windows, :quick)
        assert_receive {:hob_fake, :focus, ^quick}
        if last == :slow, do: :ok = Windows.focus(windows, name)
        send(pid, :go)
        {:ok, slow, _pid} = Task.await(opening)
        assert focused(windows) == if(last == :slow, do: name, else: :quick)
        asked = for {:hob_fake, :focus, id} <- messages(), do: id
        assert slow in asked == (last == :slow)
      end
    end

    test "stays with a window that crashes with it, and its new process hears so", %{
      windows: windows
    } do
      {:ok, a, _pid} = Windows.open(windows, :a, Forwarding, %{to: self()})
      {:ok, b, pid} = Windows.open(windows, :b, Forwarding, %{to: self()})
      assert_receive {^pid, {:window, :focus}}
      assert_receive {:hob_fake, :focus, ^b}
      flush()

      crash(windows, b, pid)
      new = Windows.whereis(windows, :b)
      assert_receive {^new, {:window, :focus}}
      crash(windows, a, Windows.whereis(windows, :a))
      assert focused(windows) == :b
      assert Fake.focused() == b
      # Nobody had to ask for it, and nobody else heard of it.
      assert messages() |> Enum.filter(&match?({:hob_fake, :focus, _id}, &1)) == []
      refute_received {_pid, {:window, :focus}}
    end

    test "is taken from no other by a crash", %{windows: windows} do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted)
      assert_receive {:hob_fake, :focus, ^b}
      flush()

      crash(windows, a, Windows.whereis(windows, :a))
      assert focused(windows) == :b
      assert [] = for({:hob_fake, :focus, id} <- messages(), do: id)
    end

    test "goes to a window that is asked for while it is being restarted", %{windows: windows} do
      test = self()
      {:ok, agent} = Agent.start_link(fn -> false end)

      mount = fn _session, socket ->
        if Agent.get_and_update(agent, &{&1, true}), do: block(test, socket)
        {:ok, socket}
      end

      {:ok, a, pid} = Windows.open(windows, :a, Scripted, %{mount: mount})
      {:ok, _b, _pid} = Windows.open(windows, :b, Scripted)
      assert focused(windows) == :b
      Process.exit(pid, :kill)
      assert_receive {:blocked, new}
      flush()
      :ok = Windows.focus(windows, :a)
      send(new, :go)
      assert_receive {:hob_fake, :focus, ^a}
      assert focused(windows) == :a
    end

    test "that the user gives counts at once, also in a window that is busy", %{windows: windows} do
      {:ok, a, a_pid} = Windows.open(windows, :a, Scripted)
      {:ok, b, b_pid} = Windows.open(windows, :b, Scripted)
      test = self()
      send(a_pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^a_pid}
      Fake.user_focus(a)
      assert [%{focused: true}, %{focused: false}] = Windows.list(windows, timeout: 10)

      # A crash in the background takes it from nobody.
      crash_beside(windows, b, b_pid)
      assert Fake.focused() == a

      # And a busy window keeps it.
      crash(windows, a, a_pid)
      assert Fake.focused() == a
    end

    test "that the user gave a window stays there when the one the app asked for crashes", %{
      windows: windows
    } do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      {:ok, b, b_pid} = Windows.open(windows, :b, Scripted)
      Fake.user_focus(a)
      crash(windows, b, b_pid)
      assert Fake.focused() == a
      assert focused(windows) == :a
    end

    test "goes to a window that is opening even if the one before it crashes", %{windows: windows} do
      test = self()
      mount = fn _session, socket -> {:ok, block(test, socket)} end
      {:ok, a, a_pid} = Windows.open(windows, :a, Scripted)
      opening = Task.async(fn -> Windows.open(windows, :b, Scripted, %{mount: mount}) end)
      assert_receive {:blocked, pid}

      crash_beside(windows, a, a_pid)
      assert Fake.focused() == a
      send(pid, :go)
      {:ok, b, _pid} = Task.await(opening)
      assert focused(windows) == :b
      assert Fake.focused() == b
    end

    test "is not taken by a window that crashed in the background, whoever asked for it before",
         %{
           windows: windows
         } do
      for ask <- [&Fake.user_focus/1, fn _id -> :ok end] do
        {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
        {:ok, b, _pid} = Windows.open(windows, :b, Scripted)
        :ok = Windows.focus(windows, :a)
        # Asked for and refused, or had it until the user clicked: either way it isn't in use.
        Fake.fail_next(b, :focus, :refused)
        :ok = Windows.focus(windows, :b)
        ask.(a)
        crash(windows, b, Windows.whereis(windows, :b))
        assert Fake.focused() == a
        assert focused(windows) == :a
      end
    end

    test "stays with a newer wish when the window that had it comes back late", %{
      windows: windows
    } do
      test = self()
      {:ok, agent} = Agent.start_link(fn -> false end)

      mount = fn _session, socket ->
        if Agent.get_and_update(agent, &{&1, true}), do: block(test, socket)
        {:ok, socket}
      end

      {:ok, _a, pid} = Windows.open(windows, :a, Scripted, %{mount: mount})
      assert focused(windows) == :a
      Process.exit(pid, :kill)
      assert_receive {:blocked, new}
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted)
      send(new, :go)
      assert state(windows, :a).pid == new
      await(fn -> state(windows, :a).status == :ok end)
      assert Fake.focused() == b
    end

    test "isn't taken from another app by a window that crashes", %{windows: windows} do
      {:ok, a, pid} = Windows.open(windows, :a, Scripted)
      assert focused(windows) == :a
      Fake.user_leaves()
      assert focused(windows) == nil
      crash(windows, a, pid)
      assert Fake.focused() == nil

      # The only window that was in use keeps it.
      Fake.user_focus(a)
      crash(windows, a, Windows.whereis(windows, :a))
      assert Fake.focused() == a
    end

    test "is not wasted on a window that is closed while it opens", %{windows: windows} do
      test = self()
      mount = fn _session, socket -> {:ok, block(test, socket)} end
      {:ok, _c, _pid} = Windows.open(windows, :c, Scripted)
      b = Task.async(fn -> Windows.open(windows, :b, Scripted, %{mount: mount}) end)
      assert_receive {:blocked, b_pid}
      a = Task.async(fn -> Windows.open(windows, :a, Scripted, %{mount: mount}) end)
      assert_receive {:blocked, a_pid}
      closing = Task.async(fn -> Windows.close(windows, :a, force: true) end)
      await(fn -> Windows.whereis(windows, :a) == nil end)

      send(a_pid, :go)
      assert Task.await(closing) == :ok
      _opened_or_closed = Task.await(a)
      send(b_pid, :go)
      {:ok, b, _pid} = Task.await(b)
      assert Fake.focused() == b
    end

    test "is not kept for a window that never opens", %{windows: windows} do
      test = self()
      {:ok, _c, _pid} = Windows.open(windows, :c, Scripted)

      slow = fn result ->
        fn _session, socket ->
          block(test, socket) && if(result == :ok, do: {:ok, socket}, else: result)
        end
      end

      b = Task.async(fn -> Windows.open(windows, :b, Scripted, %{mount: slow.(:ok)}) end)
      assert_receive {:blocked, b_pid}

      a =
        Task.async(fn -> Windows.open(windows, :a, Scripted, %{mount: slow.({:error, :no})}) end)

      assert_receive {:blocked, a_pid}

      send(b_pid, :go)
      {:ok, b, _pid} = Task.await(b)
      send(a_pid, :go)
      assert Task.await(a) == {:error, :no}
      assert Fake.focused() == b
      assert focused(windows) == :b
    end

    test "goes to a window the app asked for even if the user clicks another while it opens", %{
      windows: windows
    } do
      test = self()
      mount = fn _session, socket -> {:ok, block(test, socket)} end
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      {:ok, _c, _pid} = Windows.open(windows, :c, Scripted)
      opening = Task.async(fn -> Windows.open(windows, :b, Scripted, %{mount: mount}) end)
      assert_receive {:blocked, pid}
      Fake.user_focus(a)
      assert focused(windows) == :a
      send(pid, :go)
      {:ok, b, _pid} = Task.await(opening)
      assert Fake.focused() == b
    end

    test "is told to the window that gets it", %{windows: windows} do
      test = self()

      {:ok, _a, pid} =
        Windows.open(windows, :a, Forwarding, %{to: test})

      assert_receive {^pid, {:window, :focus}}
    end

    test "that can't be asked for harms nobody", %{windows: windows} do
      {:ok, a, pid} = Windows.open(windows, :a, Scripted)
      assert focused(windows) == :a

      for reason <- [:refused, fn -> raise "failed" end] do
        Fake.fail_next(a, :focus, reason)
        log = capture_log(fn -> assert Windows.focus(windows, :a) == :ok end)
        assert log =~ "Hob.Native.focus/1 failed for window #{a}"
      end

      assert Windows.whereis(windows, :a) == pid

      # Nor is the window said to have it.
      {:ok, _b, _pid} = Windows.open(windows, :b, Scripted)
      Fake.fail_next(a, :focus, :refused)
      :ok = Windows.focus(windows, :a)
      assert focused(windows) == :b
    end
  end

  describe "the close button of a window that has no process" do
    setup %{windows: windows} do
      test = self()
      {:ok, agent} = Agent.start_link(fn -> false end)

      mount = fn _session, socket ->
        if Agent.get_and_update(agent, &{&1, true}), do: block(test, socket)
        {:ok, socket}
      end

      close = fn socket -> send(test, :asked) && {:close, socket} end
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{mount: mount, close: close})
      %{id: id, pid: pid}
    end

    test "closes it at once, though the next one is stuck in mount/3", %{
      windows: windows,
      id: id,
      pid: pid
    } do
      Process.exit(pid, :kill)
      assert_receive {:blocked, stuck}
      monitor = Process.monitor(stuck)
      assert Fake.windows()[id].open?

      # A click on the old picture is nobody's.
      Fake.click(id, :old)
      Fake.push(id, {:window, :close_request})
      assert_receive {:hob_fake, :close, ^id, []}
      assert_receive {:DOWN, ^monitor, :process, ^stuck, :killed}
      await(fn -> :sys.get_state(windows).windows == %{} end)
      refute_received :asked

      # The name is free.
      assert {:ok, _new_id, _pid} = Windows.open(windows, :a, Scripted)
    end

    test "counts if it was pressed just before the process died", %{
      windows: windows,
      id: id,
      pid: pid
    } do
      :sys.suspend(pid)
      Fake.push(id, {:window, :close_request})
      Process.exit(pid, :kill)
      assert_receive {:hob_fake, :close, ^id, []}
      await(fn -> :sys.get_state(windows).windows == %{} end)
    end

    test "asks the next one if that has the window by the time it is heard", %{
      windows: windows,
      id: id,
      pid: pid
    } do
      Process.exit(pid, :kill)
      assert_receive {:blocked, new}
      send(new, :go)
      await(fn -> state(windows, :a).status == :ok end)
      send(windows, {:hob_close_request, id})
      assert_receive :asked
      await(fn -> Windows.whereis(windows, :a) == nil end)
      refute Fake.windows()[id].open?
    end
  end

  describe "the close button of a window whose process dies" do
    setup %{windows: windows} do
      test = self()
      close = fn socket -> {:stay, block(test, socket)} end
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{close: close})
      Fake.push(id, {:window, :close_request})
      assert_receive {:blocked, ^pid}
      %{id: id, pid: pid}
    end

    test "while it answers leaves it closed", %{windows: windows, id: id, pid: pid} do
      log =
        capture_log(fn ->
          Process.exit(pid, :kill)
          await(fn -> Windows.whereis(windows, :a) == nil end)
        end)

      assert log =~ "crashed while it was asked to close, and stays closed. Reason: :killed"
      refute log =~ "restarted"
      refute Fake.windows()[id].open?
      assert Windows.list(windows) == []
    end

    test "after it refused has no say", %{windows: windows, id: id, pid: pid} do
      send(pid, :go)
      assert state(windows, :a).status == :ok
      crash(windows, id, pid)
      assert state(windows, :a).id == id
    end

    test "opens the name again if that was asked for meanwhile", %{windows: windows, pid: pid} do
      opening = :gen_server.send_request(windows, open_request(:a, %{version: 2}))
      assert :gen_server.wait_response(opening, 20) == :timeout
      Process.exit(pid, :kill)
      assert {:reply, {:ok, _id, _pid}} = :gen_server.receive_response(opening, 1_000)
      assert state(windows, :a).assigns == %{version: 2}
    end
  end

  describe "focus" do
    test "goes by when a window was asked for, not by when it was ready", %{windows: windows} do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      test = self()
      mount = fn _session, socket -> {:ok, block(test, socket)} end

      Fake.click(
        a,
        &(&1 |> Socket.open_window(:b, Scripted, %{mount: mount}) |> Socket.focus_window(:a))
      )

      assert_receive {:blocked, b_pid}
      send(b_pid, :go)
      await(fn -> match?(%{status: :ok}, state(windows, :b)) end)
      assert focused(windows) == :a
    end

    test "of a name that waits to be opened again is for the new window", %{windows: windows} do
      test = self()
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, b, b_pid} = Windows.open(windows, :b, Scripted, %{terminate: terminate})
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      Fake.click(b, &Socket.close_window/1)
      assert_receive {:blocked, ^b_pid}
      assert Windows.focus(windows, :b) == {:error, :not_found}

      Fake.click(
        a,
        &(&1
          |> Socket.open_window(:b, Scripted)
          |> Socket.focus_window(:a)
          |> Socket.focus_window(:b))
      )

      await(fn -> Windows.focus(windows, :b) == :ok end)
      :ok = Windows.focus(windows, :a)
      :ok = Windows.focus(windows, :b)
      send(b_pid, :go)
      await(fn -> focused(windows) == :b end)
      assert state(windows, :b).id != b
    end

    test "stays where it was put since when a waiting open comes to nothing", %{windows: windows} do
      test = self()
      close = fn socket -> {:stay, block(test, socket)} end
      {:ok, a, pid} = Windows.open(windows, :a, Scripted, %{close: close})
      for name <- [:b, :c], do: Windows.open(windows, name, Scripted)

      # The open is the last to ask for :a, or something else is asked for after it.
      for {since, focused} <- [{[], :a}, {[:c], :c}, {[:c, a], :a}, {[a, :b], :b}] do
        :ok = Windows.focus(windows, :b)
        closing = Task.async(fn -> Windows.close(windows, :a) end)
        assert_receive {:blocked, ^pid}
        opening = :gen_server.send_request(windows, open_request(:a, %{}))
        for target <- since, do: :ok = Windows.focus(windows, target)
        send(pid, :go)
        assert Task.await(closing) == {:error, :refused}
        assert {:reply, {:ok, ^a, ^pid}} = :gen_server.receive_response(opening, 1_000)
        assert focused(windows) == focused
      end
    end

    test "goes back to the window before when one closes", %{windows: windows} do
      for name <- [:a, :b, :c], do: Windows.open(windows, name, Scripted)
      :ok = Windows.focus(windows, :a)
      :ok = Windows.close(windows, :a)
      assert focused(windows) == :c
      :ok = Windows.close(windows, :c)
      assert focused(windows) == :b
    end
  end

  describe "isolation" do
    test "a handler that sleeps in one window delays no other", %{windows: windows} do
      {:ok, a, a_pid} = Windows.open(windows, :a, Scripted, %{count: 0})
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted, %{count: 0})
      test = self()

      Fake.click(a, fn socket -> block(test, count(socket)) end)
      assert_receive {:blocked, ^a_pid}

      Fake.click(b, &count/1)
      assert_receive {:hob_fake, :update, ^b, %{tree: %{count: 1}}, 1}
      Fake.push(b, {:change, :text, "typed"})
      assert_receive {:hob_fake, :update, ^b, %{tree: %{count: 1, text: "typed"}}, 2}

      assert [%{name: :a, status: :busy, assigns: nil}, %{name: :b, status: :ok}] =
               Windows.list(windows, timeout: 20)

      refute_received {:hob_fake, :update, ^a, _frame, _drained}
      send(a_pid, :go)
      assert_receive {:hob_fake, :update, ^a, %{tree: %{count: 1}}, 1}
    end

    test "a crash leaves the other windows alone, and the window comes back as it was opened",
         %{windows: windows} do
      {:ok, a, a_pid} = Windows.open(windows, :a, Scripted, %{count: 7}, title: "A", size: {8, 9})
      {:ok, _id, b_pid} = Windows.open(windows, :b, Scripted, %{count: 0})
      Fake.click(a, &count/1)
      assert_receive {:hob_fake, :update, ^a, %{tree: %{count: 8}}, 1}
      send(b_pid, {:run, &count/1})
      assert state(windows, :b).assigns.count == 1

      log = capture_log(fn -> crash(windows, a, a_pid) end)

      assert log =~ "its assigns are lost"
      assert %{id: ^a, pid: new_pid, assigns: %{count: 7}} = state(windows, :a)
      assert new_pid != a_pid
      # The window was there all the time.
      assert Enum.any?(Fake.log(a), &match?({:take_over, %{tree: %{count: 7}}}, &1))
      refute Enum.any?(Fake.log(a), &match?({:close, _dropped, _by}, &1))

      assert Fake.windows()[a].options ==
               Map.delete(Options.new!(title: "A", size: {8, 9}), :remember)

      assert %{pid: ^b_pid, assigns: %{count: 1}} = state(windows, :b)
      # Restarting it doesn't bring it to the front.
      assert focused(windows) == :b
    end

    test "the coordinator hears nothing while windows handle ordinary events", %{
      windows: windows
    } do
      {:ok, a, pid} = Windows.open(windows, :a, Scripted, %{close: &{:stay, &1}})
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted, %{count: 0})
      test = self()

      # It is done with opening them.
      assert focused(windows) == :b
      :erlang.trace(windows, true, [:receive])

      Fake.inject_on_next_drain(a, [{:change, :text, "during"}])
      Fake.push(a, {:change, :text, "typed"})
      Fake.click(a, fn _socket -> raise "failed" end)
      Fake.click(a, :nobody)
      Fake.click(a, &Socket.start_async(&1, :work, fn -> :done end))
      Fake.click(b, &count/1)
      assert_receive {:hob_fake, :update, ^b, %{tree: %{count: 1}}, 1}
      assert_receive {:hob_fake, :update, ^a, %{tree: %{work: {:ok, :done}}}, _drained}
      send(pid, {:run, fn socket -> send(test, :handled) && socket end})
      assert_receive :handled

      # Nothing yet, though the trace does see what the coordinator is sent.
      refute_received {:trace, ^windows, :receive, _message}
      assert Windows.whereis(windows, :a) == pid
      assert_received {:trace, ^windows, :receive, {:"$gen_call", _from, {:whereis, :a}}}
    end
  end

  describe "restarting" do
    test "stops at the cap, and the window can be opened again", %{windows: windows} do
      {:ok, id, _pid} = Windows.open(windows, :a, Scripted, %{count: 0})
      {:ok, _id, other} = Windows.open(windows, :b, Scripted)

      log =
        capture_log(fn ->
          for _restart <- 1..5, do: crash(windows, id, Windows.whereis(windows, :a))
          Process.exit(Windows.whereis(windows, :a), :kill)
          await(fn -> Windows.whereis(windows, :a) == nil end)
        end)

      assert log =~ "is being given up on"
      # One window, which stayed until the end.
      assert [{:open, _frame} | log] = Fake.log(id)
      assert Enum.count(log, &match?({:take_over, _frame}, &1)) == 5
      assert {:close, [], :other} = List.last(log)
      assert Enum.count(log, &match?({:close, _dropped, _by}, &1)) == 1
      assert [%{name: :b, pid: ^other}] = Windows.list(windows)

      # Opened by the app, it starts with a clean record.
      {:ok, new, pid} = Windows.open(windows, :a, Scripted)
      crash(windows, new, pid)
      assert %{id: ^new, status: :ok} = state(windows, :a)
    end

    test "is given up on when the window can't be mounted again", %{windows: windows} do
      {:ok, agent} = Agent.start_link(fn -> {:ok, :first} end)

      mount = fn _session, socket ->
        case Agent.get_and_update(agent, &{&1, {:error, :gone}}) do
          {:ok, _} -> {:ok, socket}
          error -> error
        end
      end

      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{mount: mount})

      log =
        capture_log(fn ->
          Process.exit(pid, :kill)
          await(fn -> Windows.whereis(windows, :a) == nil end)
        end)

      assert log =~ "could not be restarted: :gone"
      refute Fake.windows()[id].open?
    end

    test "answers an open that came during it", %{windows: windows} do
      test = self()
      {:ok, agent} = Agent.start_link(fn -> false end)

      mount = fn _session, socket ->
        if Agent.get_and_update(agent, &{&1, true}), do: block(test, socket)
        {:ok, socket}
      end

      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{mount: mount})
      Process.exit(pid, :kill)
      assert_receive {:blocked, new}
      opening = Task.async(fn -> Windows.open(windows, :a, Scripted) end)
      assert Task.yield(opening, 20) == nil
      send(new, :go)
      assert Task.await(opening) == {:ok, id, new}
    end

    test "is seen by an open that comes before the news of the crash", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      monitor = Process.monitor(pid)
      :sys.suspend(windows)
      opening = :gen_server.send_request(windows, open_request(:a, %{}))
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      :sys.resume(windows)

      assert {:reply, {:ok, ^id, new}} = :gen_server.receive_response(opening, 1_000)
      assert new != pid
    end

    test "waits for terminate/2, though not for ever", %{windows: _windows} do
      :ok = stop_supervised(Windows)
      windows = start_supervised!({Windows, native: Fake, close_timeout: 50}, id: :short)
      test = self()
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{terminate: terminate})

      log =
        capture_log(fn ->
          Fake.fail_next(id, :drain, :lock_failed)
          Fake.click(id, :any)
          assert_receive {:blocked, ^pid}

          # An open is not given the dying process, which is killed in the end.
          assert {:ok, ^id, new} = Windows.open(windows, :a, Scripted)
          assert new != pid
          send(test, {:new, new})
        end)

      refute Process.alive?(pid)
      assert_received {:new, new}
      # The next crash has a reason of its own.
      assert capture_log(fn -> crash(windows, id, new) end) =~ "assigns are lost. Reason: :killed"
      # OTP logs the reason only once terminate/2 has returned.
      assert log =~ "being restarted; its assigns are lost. Reason: {:drain_failed, :lock_failed}"
    end

    test "survives any exit reason", %{windows: windows} do
      {:ok, _id, other} = Windows.open(windows, :other, Scripted)

      for reason <- [
            {%RuntimeError{message: "x"}, {GenServer, :call, [1, 2]}},
            {:odd, [{Mod, :fun, 1, [file: %{}, line: %{}]}]},
            {:improper, [{Mod, :fun, 1, []} | :tail]}
          ] do
        {:ok, id, pid} = Windows.open(windows, :a, Scripted)
        :ok = GenServer.stop(pid, reason)
        await(fn -> match?(%{id: ^id, status: :ok}, state(windows, :a)) end)
      end

      assert Windows.whereis(windows, :other) == other
    end

    test "opens the window anew if the native side fails to keep it", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{count: 1})
      Fake.fail_next(id, :keep, fn -> raise "failed" end)
      log = capture_log(fn -> crash(windows, id, pid) end)

      assert log =~ "Hob.Native.keep/1 failed for window #{id}"
      assert [_, {:close, [], :other}, {:open, _frame} | _] = Fake.log(id) -- [:focus]
      assert state(windows, :a).assigns == %{count: 1}
    end

    test "gives a window that couldn't be kept the focus back", %{windows: windows} do
      {:ok, _a, _pid} = Windows.open(windows, :a, Scripted)
      {:ok, b, pid} = Windows.open(windows, :b, Scripted)
      Fake.fail_next(b, :keep, :refused)
      crash(windows, b, pid)
      assert Fake.focused() == b
      assert focused(windows) == :b
    end

    test "leaves no window behind when the coordinator is killed during terminate/2" do
      test = self()
      :ok = stop_supervised(Windows)
      {:ok, windows} = GenServer.start(Windows, native: Fake)
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{terminate: terminate})
      Fake.fail_next(id, :drain, :lock_failed)
      Fake.click(id, :any)
      assert_receive {:blocked, ^pid}
      assert Fake.windows()[id].open?

      monitor = Process.monitor(pid)
      Process.exit(windows, :kill)
      send(pid, :go)
      assert_receive {:DOWN, ^monitor, :process, ^pid, _reason}
      await(fn -> not Fake.windows()[id].open? end)
    end

    test "is for one coordinator: a second one isn't started, and the first goes on", %{
      windows: windows
    } do
      Process.flag(:trap_exit, true)
      {:ok, id, _pid} = Windows.open(windows, :a, Scripted)
      assert Windows.start_link(native: Fake) == {:error, :already_followed}
      assert Fake.windows()[id].open?
      Fake.user_leaves()
      Fake.user_focus(id)
      assert focused(windows) == :a
    end

    test "leaves no window behind when the next coordinator starts during terminate/2" do
      test = self()
      :ok = stop_supervised(Windows)
      {:ok, windows} = GenServer.start(Windows, native: Fake)
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{terminate: terminate})
      Fake.fail_next(id, :drain, :lock_failed)
      Fake.click(id, :any)
      assert_receive {:blocked, ^pid}

      monitor = Process.monitor(windows)
      Process.exit(windows, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^windows, :killed}
      next = start_supervised!({Windows, native: Fake}, id: :next)
      # It has a process yet.
      assert Fake.windows()[id].open?
      {:ok, own, _pid} = Windows.open(next, :a, Scripted)

      send(pid, :go)
      await(fn -> not Fake.windows()[id].open? end)
      assert Fake.windows()[own].open?
    end

    test "survives a native side that fails to keep and to close the window", %{
      windows: windows
    } do
      {:ok, _id, other} = Windows.open(windows, :other, Scripted)
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)

      for operation <- [:keep, :close],
          do: Fake.fail_next(id, operation, fn -> raise "failed" end)

      log =
        capture_log(fn ->
          Process.exit(pid, :kill)
          await(fn -> Windows.whereis(windows, :a) == nil end)
        end)

      assert log =~ "Hob.Native.close/1 failed for window #{id}"
      assert Windows.whereis(windows, :other) == other
    end

    test "messages from a process the window no longer has change nothing", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      for news <- [:hob_window_closed, :kill], do: send(windows, {news, id, self()})
      send(windows, {:hob_window_crashed, id, self(), :reason})
      assert Windows.open(windows, :a, Scripted) == {:ok, id, pid}
      assert Process.alive?(pid)
    end

    test "leaves a window alone that was stopped on purpose", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      :ok = GenServer.stop(pid, :shutdown)
      assert Windows.list(windows) == []
      refute Fake.windows()[id].open?
    end

    property "never happens more often than the cap allows, and always up to it" do
      check all(
              times <- WindowGenerators.timestamps(),
              cap <- integer(0..6),
              window_ms <- integer(1..400)
            ) do
        Enum.reduce(times, {[], []}, fn now, {restarts, crashes} ->
          {allowed?, restarts} = Windows.record_restart(restarts, cap, window_ms, now)
          recent = Enum.count(crashes, &(now - &1 < window_ms))
          assert allowed? == recent < cap
          {restarts, [now | crashes]}
        end)
      end
    end
  end

  describe "closing" do
    test "drops what is queued and sends no tree after it", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      test = self()
      Fake.click(id, &block(test, &1))
      assert_receive {:blocked, ^pid}
      Fake.push(id, {:change, :text, "late"})

      assert Windows.close(windows, :a, force: true, timeout: 20) == :ok
      refute Process.alive?(pid)
      assert_receive {:hob_fake, :close, ^id, [{:change, :text, "late"}]}
      assert {:close, _dropped, _by} = List.last(Fake.log(id))
      assert Windows.close(windows, :a) == {:error, :not_found}
    end

    test "waits for terminate/2, with the native window gone already", %{windows: windows} do
      test = self()

      terminate = fn reason, socket ->
        send(test, {:terminate, reason, Fake.windows()[socket.__hob__.window_id].open?})
      end

      for {name, opts, reason} <- [{:a, [], :normal}, {:b, [force: true], :shutdown}] do
        {:ok, _id, _pid} = Windows.open(windows, name, Scripted, %{terminate: terminate})
        assert Windows.close(windows, name, opts) == :ok
        assert_received {:terminate, ^reason, false}
      end
    end

    test "by force gives the window all the time it was given" do
      :ok = stop_supervised(Windows)
      windows = start_supervised!({Windows, native: Fake, close_timeout: 20}, id: :short)
      test = self()
      terminate = fn _reason, socket -> block(test, socket) && send(test, :saved) end

      for {name, timeout} <- [a: 60_000, b: :infinity] do
        {:ok, _id, pid} = Windows.open(windows, name, Scripted, %{terminate: terminate})
        opts = [force: true, timeout: timeout]
        closing = Task.async(fn -> Windows.close(windows, name, opts) end)
        assert_receive {:blocked, ^pid}
        # Longer than the 20 ms it would have had.
        assert Task.yield(closing, 60) == nil
        send(pid, :go)
        assert Task.await(closing) == :ok
        assert_received :saved
      end
    end

    test "a window that doesn't answer in time closes when it gets to it", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      test = self()
      send(pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^pid}

      assert Windows.close(windows, :a, timeout: 20) == {:error, :timeout}
      assert Process.alive?(pid)
      send(pid, :go)
      assert_receive {:hob_fake, :close, ^id, []}
    end

    test "a window that closed itself stays closed even if closing its native window fails", %{
      windows: windows
    } do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      monitor = Process.monitor(pid)
      Fake.fail_next(id, :close, fn -> raise "failed" end)
      Fake.click(id, &Socket.close_window/1)
      assert_receive {:DOWN, ^monitor, :process, ^pid, _reason}
      assert Windows.list(windows) == []
      refute Fake.windows()[id].open?
    end

    test "a window that dies while it is being asked is not restarted", %{windows: windows} do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      test = self()
      send(pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^pid}

      assert Windows.close(windows, :a, timeout: 20) == {:error, :timeout}
      Process.exit(pid, :kill)
      assert_receive {:hob_fake, :close, ^id, []}
      assert Windows.list(windows) == []
    end

    test "opening the name of a window that is closing waits until it is gone", %{
      windows: windows
    } do
      test = self()
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, old, pid} = Windows.open(windows, :a, Scripted, %{terminate: terminate})
      Fake.click(old, &Socket.close_window/1)
      assert_receive {:blocked, ^pid}

      opening = Task.async(fn -> Windows.open(windows, :a, Scripted, %{again: true}) end)
      assert_receive {:hob_fake, :close, ^old, []}
      assert Windows.whereis(windows, :a) == nil
      refute_receive {:hob_fake, :open, _new, %{tree: %{again: true}}, _drained}, 20

      send(pid, :go)
      assert {:ok, new, _pid} = Task.await(opening)
      assert new != old
      assert [%{id: ^new, assigns: %{again: true}}] = Windows.list(windows)
    end

    test "opening the name of a stuck window that is closed by force leaves no native window",
         %{windows: windows} do
      {:ok, old, pid} = Windows.open(windows, :a, Scripted)
      test = self()
      send(pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^pid}

      closing = Task.async(fn -> Windows.close(windows, :a, force: true, timeout: 50) end)
      await(fn -> Windows.whereis(windows, :a) == nil end)
      assert {:ok, new, _pid} = Windows.open(windows, :a, Scripted)

      assert Task.await(closing) == :ok
      assert %{^old => %{open?: false}, ^new => %{open?: true}} = Fake.windows()
    end

    test "an open that came while the window was asked goes by the answer", %{windows: windows} do
      for answer <- [:stay, :close] do
        test = self()
        close = fn socket -> {answer, block(test, socket)} end
        {:ok, old, pid} = Windows.open(windows, answer, Scripted, %{close: close})
        closing = Task.async(fn -> Windows.close(windows, answer) end)
        assert_receive {:blocked, ^pid}
        opening = Task.async(fn -> Windows.open(windows, answer, Scripted) end)
        assert Task.yield(opening, 20) == nil

        send(pid, :go)
        {:ok, new, _pid} = Task.await(opening)

        if answer == :stay,
          do: assert({Task.await(closing), new} == {{:error, :refused}, old}),
          else: assert({Task.await(closing), new != old} == {:ok, true})
      end
    end
  end

  describe "a window that is closing already" do
    setup %{windows: windows} do
      test = self()
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{terminate: terminate})
      Fake.click(id, &Socket.close_window/1)
      assert_receive {:blocked, ^pid}
      %{id: id, pid: pid}
    end

    test "closes for everyone once its process has ended", %{windows: windows, pid: pid} do
      closing =
        for force? <- [false, true],
            do: Task.async(fn -> Windows.close(windows, :a, force: force?) end)

      assert Task.yield_many(closing, 20) |> Enum.map(&elem(&1, 1)) == [nil, nil]
      send(pid, :go)
      assert Task.await_many(closing) == [:ok, :ok]
    end

    test "is killed sooner if asked to", %{windows: windows, pid: pid} do
      assert Windows.close(windows, :a, timeout: 20) == {:error, :timeout}
      assert Process.alive?(pid)
      closing = Task.async(fn -> Windows.close(windows, :a, force: true, timeout: 20) end)
      # Well before the 5 seconds it had.
      assert Task.await(closing, 2_000) == :ok
      refute Process.alive?(pid)
    end

    test "is not given more time by a later close", %{windows: windows, pid: pid} do
      closing =
        for timeout <- [50, 60_000],
            do: :gen_server.send_request(windows, {:close, :a, true, timeout})

      for close <- closing do
        assert {:reply, :ok} = :gen_server.receive_response(close, 2_000)
      end

      refute Process.alive?(pid)
    end

    test "gives up an open that waits for it when its name is closed again", %{windows: windows} do
      opening = :gen_server.send_request(windows, open_request(:a, %{version: 2}))
      assert Windows.close(windows, :a, force: true, timeout: 0) == :ok
      assert {:reply, {:error, :closed}} = :gen_server.receive_response(opening, 1_000)
      assert Windows.list(windows) == []
      assert :sys.get_state(windows).wanted == []
    end

    test "still makes way for a waiting open when it is closed by ID", %{windows: windows, id: id} do
      opening = :gen_server.send_request(windows, open_request(:a, %{version: 2}))
      assert Windows.close(windows, id, force: true, timeout: 0) == :ok
      assert {:reply, {:ok, new, _pid}} = :gen_server.receive_response(opening, 1_000)
      assert [%{id: ^new, assigns: %{version: 2}}] = Windows.list(windows)
    end
  end

  test "an open that a close gave up is still answered with the window if it refuses", %{
    windows: windows
  } do
    test = self()
    close = fn socket -> {:stay, block(test, socket)} end
    {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{close: close})
    first = Task.async(fn -> Windows.close(windows, :a) end)
    assert_receive {:blocked, ^pid}
    opening = :gen_server.send_request(windows, open_request(:a, %{}))
    second = :gen_server.send_request(windows, {:close, :a, false, 5_000})
    assert :gen_server.wait_response(opening, 20) == :timeout

    send(pid, :go)
    assert Task.await(first) == {:error, :refused}
    assert_receive {:blocked, ^pid}
    send(pid, :go)
    assert {:reply, {:error, :refused}} = :gen_server.receive_response(second, 1_000)
    assert {:reply, {:ok, ^id, ^pid}} = :gen_server.receive_response(opening, 1_000)
  end

  test "an open is given up only if the close that came after it is what closes the window", %{
    windows: windows
  } do
    test = self()
    # Refuses the first two times it is asked.
    close = fn socket ->
      block(test, socket)
      socket = Socket.update(socket, :asked, &(&1 + 1))
      if socket.assigns.asked > 2, do: {:close, socket}, else: {:stay, socket}
    end

    for {last, answer} <- [by_id: :ok, by_name: {:error, :closed}] do
      {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{close: close, asked: 0})
      ask = &:gen_server.send_request(windows, {:close, &1, false, 60_000})
      first = ask.(id)
      opening = :gen_server.send_request(windows, open_request(:a, %{version: 2}))
      second = ask.(:a)
      third = ask.(if(last == :by_id, do: id, else: :a))

      for {close, result} <- [{first, :stay}, {second, :stay}, {third, :close}] do
        assert_receive {:blocked, ^pid}
        send(pid, :go)
        result = if result == :stay, do: {:error, :refused}, else: :ok
        assert {:reply, ^result} = :gen_server.receive_response(close, 1_000)
      end

      assert {:reply, reply} = :gen_server.receive_response(opening, 1_000)
      assert if(answer == :ok, do: match?({:ok, _id, _pid}, reply), else: reply == answer)
      if answer == :ok, do: :ok = Windows.close(windows, :a)
    end
  end

  test "a window that closes itself is killed if its terminate/2 never ends" do
    :ok = stop_supervised(Windows)
    windows = start_supervised!({Windows, native: Fake, close_timeout: 50}, id: :short)
    {:ok, id, pid} = Windows.open(windows, :a, Scripted, %{terminate: fn _, _ -> hang() end})
    monitor = Process.monitor(pid)
    Fake.click(id, &Socket.close_window/1)
    assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}, 1_000
    assert Windows.list(windows) == []
  end

  describe "requests from callbacks" do
    test "open, focus and close other windows once the callback has returned", %{
      windows: windows
    } do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)

      Fake.click(a, &Socket.open_window(&1, :b, Scripted, %{count: 10}, title: "B"))
      assert_receive {:hob_fake, :open, b, %{tree: %{count: 10}}, 0}
      assert Fake.windows()[b].options == Map.delete(Options.new!(title: "B"), :remember)
      await(fn -> focused(windows) == :b end)

      Fake.click(a, &Socket.focus_window(&1, :self))
      await(fn -> focused(windows) == :a end)

      Fake.click(a, &Socket.close_window(&1, :b))
      assert_receive {:hob_fake, :close, ^b, []}
      await(fn -> Enum.map(Windows.list(windows), & &1.name) == [:a] end)
    end

    test "closing another window asks it", %{windows: windows} do
      {:ok, a, a_pid} = Windows.open(windows, :a, Scripted)
      test = self()
      close = fn socket -> send(test, :asked) && {:stay, socket} end
      {:ok, _b, b_pid} = Windows.open(windows, :b, Scripted, %{close: close})

      Fake.click(a, &Socket.close_window(&1, :b))
      assert_receive :asked
      assert Enum.map(Windows.list(windows), & &1.pid) == [a_pid, b_pid]
    end

    test "are carried out in order: close then open replaces a window", %{windows: windows} do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted, %{version: 1})
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted, %{version: 1})

      replace = fn name ->
        &(&1 |> Socket.close_window(name) |> Socket.open_window(name, Scripted, %{version: 2}))
      end

      Fake.click(a, replace.(:b))
      assert_receive {:hob_fake, :close, ^b, []}
      assert_receive {:hob_fake, :open, _new, %{tree: %{version: 2}}, 0}

      Fake.click(a, replace.(:a))
      assert_receive {:hob_fake, :close, ^a, []}
      assert_receive {:hob_fake, :open, _new, %{tree: %{version: 2}}, 0}

      await(fn -> Enum.map(Windows.list(windows), & &1.assigns[:version]) == [2, 2] end)
    end

    test "are carried out in order: a close is about the open before it too", %{windows: windows} do
      {:ok, a, _pid} = Windows.open(windows, :a, Scripted)
      {:ok, b, _pid} = Windows.open(windows, :b, Scripted)

      Fake.click(
        a,
        &(&1
          |> Socket.close_window(:b)
          |> Socket.open_window(:b, Scripted, %{version: 2})
          |> Socket.close_window(:b)
          |> Socket.open_window(:last, Scripted))
      )

      assert_receive {:hob_fake, :close, ^b, []}
      await(fn -> Enum.map(Windows.list(windows), & &1.name) == [:a, :last] end)
      refute_received {:hob_fake, :open, _id, %{tree: %{version: 2}}, 0}
    end

    test "made while agreeing to close can open the same name again", %{windows: windows} do
      close = fn socket -> {:close, Socket.open_window(socket, :a, Scripted, %{version: 2})} end
      {:ok, a, pid} = Windows.open(windows, :a, Scripted, %{close: close})
      :erlang.trace(pid, true, [:send])
      Fake.push(a, {:window, :close_request})
      assert_receive {:hob_fake, :close, ^a, []}
      assert_receive {:hob_fake, :open, _new, %{tree: %{version: 2}}, 0}

      # The other way round it would usually work too: the window is quick to end.
      {:messages, messages} = Process.info(self(), :messages)
      sent = for {:trace, ^pid, :send, news, ^windows} <- messages, do: elem(news, 0)
      assert sent == [:hob_close_asked, :hob_window_closed, :hob_window_request]
    end
  end

  describe "quitting" do
    setup do
      :ok = stop_supervised(Windows)
      test = self()
      options = [native: Fake, close_timeout: 200, on_quit: fn -> send(test, :quit) end]
      %{windows: start_supervised!({Windows, options}, id: :quitting)}
    end

    # Asks the test, which answers with `{pid, answer}`.
    defp asks(test, name) do
      fn socket ->
        send(test, {:asked, name, self()})

        receive do
          {:answer, answer} -> {answer, Socket.update(socket, :asked, &(&1 + 1))}
        end
      end
    end

    defp open_asked(windows, name, args \\ %{}) do
      args = Map.merge(%{close: asks(self(), name), asked: 0}, args)
      {:ok, _id, pid} = Windows.open(windows, name, Scripted, args)
      pid
    end

    defp answer(name, answer) do
      assert_receive {:asked, ^name, pid}
      send(pid, {:answer, answer})
      pid
    end

    test "asks one after the other, and closes none before all agree", %{windows: windows} do
      test = self()
      terminate = fn reason, _socket -> send(test, {:terminated, self(), reason}) end
      pids = for name <- [:a, :b], do: open_asked(windows, name, %{terminate: terminate})
      :ok = Windows.quit(windows)
      assert_receive {:asked, :a, a}
      refute_receive {:asked, :b, _pid}, 20

      # Another quit starts nothing new.
      :ok = Windows.quit(windows)
      send(a, {:answer, :close})
      assert_receive {:asked, :b, b}
      assert [a, b] == pids
      assert Process.alive?(a)
      assert Enum.all?(Fake.windows(), fn {_id, window} -> window.open? end)
      refute_received {:terminated, _pid, _reason}

      send(b, {:answer, :close})
      assert_receive :quit
      # Everything a window has to do as it closes is done by then.
      for pid <- pids, do: assert_received({:terminated, ^pid, :shutdown})
      refute Enum.any?(Fake.windows(), fn {_id, window} -> window.open? end)
      assert Windows.list(windows) == []
      refute_received :quit
    end

    test "is called off by the first that stays, which gets the focus", %{windows: windows} do
      [a, b, c] = for name <- [:a, :b, :c], do: open_asked(windows, name)
      assert focused(windows) == :c
      :ok = Windows.quit(windows)
      assert answer(:a, :close) == a
      assert answer(:b, :stay) == b
      await(fn -> focused(windows) == :b end)
      assert %{status: :ok, assigns: %{asked: 1}} = state(windows, :a)
      assert %{assigns: %{asked: 1}} = state(windows, :b)
      refute_received {:asked, :c, _pid}
      refute_received :quit

      # As if nobody had asked: each can still refuse to close, and all are asked again.
      closing = Task.async(fn -> Windows.close(windows, :a) end)
      answer(:a, :stay)
      assert Task.await(closing) == {:error, :refused}
      :ok = Windows.quit(windows)
      for name <- [:a, :b, :c], do: answer(name, :close)
      assert_receive :quit
      for pid <- [a, b, c], do: refute(Process.alive?(pid))
    end

    test "asks a window opened meanwhile, and not one that closed by itself", %{windows: windows} do
      a = open_asked(windows, :a)
      b = open_asked(windows, :b)
      :ok = Windows.quit(windows)
      assert_receive {:asked, :a, ^a}
      open_asked(windows, :late)
      send(b, {:run, &Socket.close_window/1})
      await(fn -> Windows.whereis(windows, :b) == nil end)
      send(a, {:answer, :close})
      answer(:late, :close)
      assert_receive :quit
      refute_received {:asked, :b, _pid}
    end

    test "asks the window that the last one opens as it is asked", %{windows: windows} do
      args = %{close: asks(self(), :late), asked: 0}
      opens = &{:close, Socket.open_window(&1, :late, Scripted, args)}
      open_asked(windows, :last, %{close: opens})
      :ok = Windows.quit(windows)
      answer(:late, :stay)
      assert %{status: :ok} = state(windows, :last)
      refute_received :quit
    end

    test "opens no window any more once it closes them", %{windows: windows} do
      test = self()

      terminate = fn _reason, _socket ->
        send(test, {:ending, self()})
        receive(do: (:go_on -> :ok))
      end

      asked = Windows.open(windows, :a, Scripted, %{terminate: terminate})
      assert {:ok, _id, _pid} = asked
      other = %{terminate: fn _reason, _socket -> :ok end}
      {:ok, _id, _pid} = Windows.open(windows, :b, Scripted, other)
      :ok = Windows.quit(windows)
      assert_receive {:ending, ending}

      log =
        capture_log(fn ->
          # A new name, and that of a window which is closing.
          assert Windows.open(windows, :new, Scripted) == {:error, :closed}
          again = Task.async(fn -> Windows.open(windows, :a, Scripted) end)
          options = Hob.Window.Options.new!([])
          request = {:open_window, :asked_for, Scripted, %{}, options}
          send(windows, {:hob_window_request, request})
          assert Windows.whereis(windows, :asked_for) == nil
          send(ending, :go_on)
          assert Task.await(again) == {:error, :closed}
          assert_receive :quit
        end)

      assert log =~ "window :asked_for"
      assert log =~ "did not open: the app is quitting"
      # This one went on, so windows open again.
      assert {:ok, _id, _pid} = Windows.open(windows, :new, Scripted)
    end

    test "is possible with a stuck window though windows have for ever to close" do
      :ok = stop_supervised(:quitting)
      test = self()
      options = [native: Fake, close_timeout: :infinity, on_quit: fn -> send(test, :quit) end]
      windows = start_supervised!({Windows, options}, id: :patient)
      stuck = open_asked(windows, :stuck)

      log =
        capture_log(fn ->
          :ok = Windows.quit(windows)
          assert_receive {:asked, :stuck, ^stuck}
          # The question is given up after 5 s; then quitting asks nobody.
          Process.sleep(5_500)
          refute_received :quit
          :ok = Windows.quit(windows)
          assert_receive :quit, 7_000
        end)

      assert log =~ "did not answer in time whether the app may quit"
      refute Process.alive?(stuck)

      # One that takes long to save is waited for, and named.
      saves = fn _reason, _socket -> receive(do: (:saved -> :ok)) end
      {:ok, _id, saving} = Windows.open(windows, :saving, Scripted, %{terminate: saves})

      log =
        capture_log(fn ->
          :ok = Windows.quit(windows)
          Process.sleep(5_500)
          refute_received :quit
          assert Process.alive?(saving)
          send(saving, :saved)
          assert_receive :quit
        end)

      assert [_] = Regex.scan(~r/can't quit yet: terminate\/2 .* in :saving/, log)
    end

    test "goes on without a window that closes or crashes as it is asked", %{windows: windows} do
      crash = fn _socket -> exit(:kill_me) end
      dies = fn _socket -> Process.exit(self(), :kill) end
      closes = &{:close, Socket.close_window(&1)}
      for {name, fun} <- [a: dies, b: closes], do: open_asked(windows, name, %{close: fun})
      open_asked(windows, :last)
      :ok = Windows.quit(windows)
      answer(:last, :close)
      assert_receive :quit

      # One whose handle_close/1 only fails stays, as with its close button.
      open_asked(windows, :fails, %{close: crash})
      :ok = Windows.quit(windows)
      refute_receive :quit, 50
      assert %{status: :ok} = state(windows, :fails)
    end

    test "is given up for a window that doesn't answer, and does without it the next time", %{
      windows: windows
    } do
      a = open_asked(windows, :a)
      stuck = open_asked(windows, :stuck)

      log =
        capture_log(fn ->
          :ok = Windows.quit(windows)
          answer(:a, :close)
          assert_receive {:asked, :stuck, ^stuck}
          await(fn -> focused(windows) == :stuck end)
          Process.sleep(300)
        end)

      assert log =~ "did not answer in time whether the app may quit"
      assert Process.alive?(a) and Process.alive?(stuck)
      refute_received :quit

      :ok = Windows.quit(windows)
      answer(:a, :close)
      assert_receive :quit, 2_000
      refute Process.alive?(stuck)
    end

    test "asks one again that has answered late", %{windows: windows} do
      late = open_asked(windows, :late)
      :ok = Windows.quit(windows)
      assert_receive {:asked, :late, ^late}
      Process.sleep(300)
      send(late, {:answer, :close})
      assert %{status: :ok, assigns: %{asked: 1}} = state(windows, :late)
      refute_received :quit
      :ok = Windows.quit(windows)
      answer(:late, :stay)
      assert %{status: :ok, assigns: %{asked: 2}} = state(windows, :late)
      refute_received :quit
    end

    test "of the system asks each window, and answers yes when all is done", %{windows: windows} do
      a = open_asked(windows, :a)
      b = open_asked(windows, :b)
      send(windows, {:hob_quit, :system, 60_000})
      answer(:a, :close)
      assert_receive {:asked, :b, ^b}
      refute_received {:hob_fake, :quit_answer, _answer}
      send(b, {:answer, :close})
      assert_receive {:hob_fake, :quit_answer, :yes}
      assert_received :quit
      refute Process.alive?(a) or Process.alive?(b)
    end

    test "of the system is told no as soon as one stays", %{windows: windows} do
      for name <- [:a, :b], do: open_asked(windows, name)
      send(windows, {:hob_quit, :system, 60_000})
      answer(:a, :stay)
      assert_receive {:hob_fake, :quit_answer, :no}
      assert %{status: :ok} = state(windows, :a)
      refute_received {:asked, :b, _pid}

      # The user's own quit has nothing to answer.
      :ok = Windows.quit(windows)
      answer(:a, :stay)
      assert %{assigns: %{asked: 2}} = state(windows, :a)
      refute_received {:hob_fake, :quit_answer, _answer}
    end

    test "of the system goes on without a stuck window, and still hears the others", %{
      windows: windows
    } do
      stuck = open_asked(windows, :stuck)
      open_asked(windows, :b)
      started = System.monotonic_time(:millisecond)
      send(windows, {:hob_quit, :system, 1_000})
      assert_receive {:asked, :stuck, ^stuck}
      answer(:b, :stay)
      assert_receive {:hob_fake, :quit_answer, :no}
      assert Process.alive?(stuck)

      send(windows, {:hob_quit, :system, 1_000})
      answer(:b, :close)
      assert_receive {:hob_fake, :quit_answer, :yes}, 5_000
      refute Process.alive?(stuck)
      # Once for the first quit's share, and the second one doesn't ask it.
      assert System.monotonic_time(:millisecond) - started < 10_000
    end

    test "of the system takes over one of the user's", %{windows: windows} do
      stuck = open_asked(windows, :stuck)
      :ok = Windows.quit(windows)
      assert_receive {:asked, :stuck, ^stuck}
      send(windows, {:hob_quit, :system, 100})
      assert_receive {:hob_fake, :quit_answer, :yes}
      assert_received :quit
      refute Process.alive?(stuck)
    end

    test "without a window just stops, and in a test only says so", %{windows: windows} do
      :ok = Windows.quit(windows)
      assert_receive :quit

      :ok = stop_supervised(:quitting)
      windows = start_supervised!({Windows, native: Fake}, id: :developing)

      log =
        capture_log(fn ->
          :ok = Windows.quit(windows)
          assert Windows.list(windows) == []
        end)

      assert log =~ "which ends the app, but not in iex and in tests"
      :ok = stop_supervised(:developing)

      # Whatever the app asks for, a test's VM goes on.
      windows = start_supervised!({Windows, native: Fake, on_quit: :stop}, id: :stops)

      log =
        capture_log(fn ->
          :ok = Windows.quit(windows)
          assert Windows.list(windows) == []
        end)

      assert log =~ "which ends the app, but not in iex and in tests"
      assert_raise ArgumentError, fn -> Windows.start_link(native: Fake, on_quit: :halt) end
    end
  end

  describe "stopping the coordinator" do
    test "waits for every window's terminate/2 and keeps its own reason", %{windows: windows} do
      test = self()

      terminate = fn _reason, socket ->
        block(test, socket)
        send(test, :saved)
      end

      for name <- [:a, :b], do: Windows.open(windows, name, Scripted, %{terminate: terminate})
      monitor = Process.monitor(windows)
      stopping = Task.async(fn -> GenServer.stop(windows, :normal) end)

      assert_receive {:blocked, first}
      assert_receive {:blocked, second}
      send(first, :go)
      assert_receive :saved
      refute_receive {:DOWN, ^monitor, :process, _pid, _reason}, 20

      send(second, :go)
      assert_receive {:DOWN, ^monitor, :process, _pid, :normal}
      assert_received :saved
      assert Task.await(stopping) == :ok
      refute Enum.any?(Fake.windows(), fn {_id, window} -> window.open? end)
    end

    test "kills a window that is stuck, and closes it" do
      :ok = stop_supervised(Windows)
      windows = start_supervised!({Windows, native: Fake, close_timeout: 50}, id: :short)
      {:ok, id, pid} = Windows.open(windows, :a, Scripted)
      test = self()
      send(pid, {:run, &block(test, &1)})
      assert_receive {:blocked, ^pid}

      :ok = GenServer.stop(windows)
      refute Process.alive?(pid)
      refute Fake.windows()[id].open?
    end

    test "is given longer by its supervisor than it gives its windows" do
      # Once for the windows, and once for the tasks that outlive them.
      assert %{shutdown: 15_000} = Windows.child_spec(native: Fake)
      assert %{shutdown: 125_000} = Windows.child_spec(native: Fake, close_timeout: 60_000)
      longest = Windows.child_spec(native: Fake, close_timeout: 0xFFFFFFFF)
      assert longest.shutdown == 0xFFFFFFFF
      assert %{shutdown: :infinity} = Windows.child_spec(native: Fake, close_timeout: :infinity)

      for timeout <- [-1, 0x100000000, nil], start <- [:child_spec, :start_link] do
        assert_raise ArgumentError, fn ->
          apply(Windows, start, [[native: Fake, close_timeout: timeout]])
        end
      end
    end

    test "waits for ever if that is what it was told" do
      options = [native: Fake, close_timeout: :infinity]
      :ok = stop_supervised(Windows)
      windows = start_supervised!({Windows, options}, id: :patient)
      test = self()
      terminate = fn _reason, socket -> block(test, socket) end
      {:ok, _id, pid} = Windows.open(windows, :a, Scripted, %{terminate: terminate})
      stopping = Task.async(fn -> GenServer.stop(windows) end)
      assert_receive {:blocked, ^pid}
      assert Task.yield(stopping, 20) == nil
      send(pid, :go)
      assert Task.await(stopping) == :ok
    end
  end

  test "a failure of the coordinator itself prints none of its state" do
    secret = "SECRET-ARGUMENT"

    # Nothing known makes it fail, so it is given a state that does, and that ends up in the
    # stacktrace: a list with the secret for a tail.
    broken = [0 | secret]
    call = fn windows -> assert catch_exit(Windows.focus(windows, :a)) end
    message = fn windows -> send(windows, {:hob_window_request, {:focus_window, :a}}) end

    :ok = stop_supervised(Windows)

    for fail <- [call, message] do
      options = [native: Fake, session: %{token: secret}, dev_warnings: false]
      {:ok, windows} = GenServer.start(Windows, options)
      {:ok, id, _pid} = Windows.open(windows, :a, Scripted, %{secret: secret})
      monitor = Process.monitor(windows)
      :sys.replace_state(windows, &put_in(%{&1 | wanted: broken}.windows[id].status, :opening))

      log =
        capture_log(fn ->
          fail.(windows)
          assert_receive {:DOWN, ^monitor, :process, ^windows, _reason}
        end)

      assert log =~ "FunctionClauseError"
      refute log =~ secret
    end
  end

  test "what OTP prints of the coordinator holds no arguments and no session" do
    secret = "SECRET-ARGUMENT"
    options = [native: Fake, session: %{token: secret}]
    :ok = stop_supervised(Windows)
    windows = start_supervised!({Windows, options}, id: :secretive)
    {:ok, _id, _pid} = Windows.open(windows, :a, Scripted, %{secret: secret}, title: secret)

    {:status, _pid, _module, [_dictionary, _status, _parent, _debug, formatted]} =
      :sys.get_status(windows)

    assert inspect(formatted) =~ ":a"
    refute inspect(formatted, limit: :infinity) =~ secret
  end

  # The heart of it: whatever the interleaving, the log of every window keeps the rules in
  # Hob.TestSupport.WindowHistory. The windows run on their own while the steps are taken, so a run also
  # depends on the scheduler: a failure may not show again with the same seed.
  property "no event is lost, handled twice or claimed by a tree too early, however windows interleave" do
    check all(steps <- WindowGenerators.window_steps([:a, :b])) do
      run_session([:a, :b], steps)
    end
  end

  defp run_session(names, steps) do
    :ok = Fake.reset()
    {:ok, gate} = Gate.start_link()

    {:ok, windows} =
      Windows.start_link(native: Fake, max_restarts: 1_000, dev_warnings: false)

    for name <- names, do: open_recorded(windows, name, gate)
    :erlang.trace(windows, true, [:receive])

    session = %{windows: windows, gate: gate, next: 1, slow: %{}, tasks: []}
    session = Enum.reduce(steps, session, &take_step/2)

    Gate.open_all(gate)
    Task.await_many(session.tasks)
    settle(windows, nil)

    for {id, _window} <- Fake.windows(), do: assert(WindowHistory.check(Fake.log(id)) == :ok)

    assert unexpected(windows) == []

    # A native window for every process and the other way round, and every ID given out for a
    # window that never came, or has gone, is forgotten (`wanted`, below).
    open = for {id, window} <- Fake.windows(), window.open?, do: id
    assert Enum.sort(Enum.map(Windows.list(windows), & &1.id)) == Enum.sort(open)

    # Nobody waits for a turn that never comes, and what list/1 says is true. Whether the right
    # window has the focus is for the examples: here nothing says which one that is.
    assert :sys.get_state(windows).wanted == []
    focused = for %{focused: true, id: id} <- Windows.list(windows), do: id
    assert focused == List.wrap(Fake.focused())

    :ok = GenServer.stop(windows)
    refute Enum.any?(Fake.windows(), fn {_id, window} -> window.open? end)
    GenServer.stop(gate)
    flush()
  end

  defp open_recorded(windows, name, gate) do
    Windows.open(windows, name, Recorded, %{gate: gate}, title: "#{name}")
  end

  defp take_step({:type, name, char}, session) do
    push(session, name, &{:change, :text, {&1, char}})
  end

  defp take_step({:type_during_drain, name, char}, session) do
    with_window(session, name, fn id ->
      Fake.inject_on_next_drain(id, [{:change, :text, {session.next, char}}])
    end)

    %{session | next: session.next + 1}
  end

  defp take_step({:click, name, action}, session) do
    session = if action == :slow, do: put_in(session.slow[name], session.next), else: session
    push(session, name, &{:click, {&1, action}, %{modifiers: []}})
  end

  defp take_step({:let_go, name}, session) do
    with %{^name => n} <- session.slow, do: Gate.open(session.gate, n)
    session
  end

  defp take_step({:close_button, name}, session) do
    with_window(session, name, &Fake.push(&1, {:window, :close_request}))
    session
  end

  defp take_step({:focus, name}, session) do
    Windows.focus(session.windows, name)
    session
  end

  defp take_step({:user_focus, name}, session) do
    with_window(session, name, &Fake.user_focus/1)
    session
  end

  defp take_step({:user_leaves, _name}, session) do
    Fake.user_leaves()
    session
  end

  defp take_step({:refuse_update, name}, session) do
    with_window(session, name, &Fake.fail_next(&1, :update, :busy))
    session
  end

  defp take_step({:tick, name}, session), do: with_process(session, name, &send(&1, :tick))

  defp take_step({:kill, name}, session),
    do: with_process(session, name, &Process.exit(&1, :kill))

  # From processes of their own: they wait for windows that wait for steps to come.
  defp take_step({:close, name, force?}, session) do
    in_task(session, fn ->
      Windows.close(session.windows, name, force: force?, timeout: 50)
    end)
  end

  defp take_step({:open, name}, session) do
    in_task(session, fn -> open_recorded(session.windows, name, session.gate) end)
  end

  defp in_task(session, fun), do: %{session | tasks: [Task.async(fun) | session.tasks]}

  defp push(session, name, event) do
    with_window(session, name, &Fake.push(&1, event.(session.next)))
    %{session | next: session.next + 1}
  end

  defp with_window(_session, name, fun) do
    Enum.find_value(Fake.windows(), fn {id, window} ->
      if window.open? and window.options.title == "#{name}", do: fun.(id)
    end)
  end

  defp with_process(session, name, fun) do
    if pid = Windows.whereis(session.windows, name), do: fun.(pid)
    session
  end

  # Settled once every window is open and asked nothing, nothing is queued or running, and
  # asking changed nothing. Asking is what waits: a window answers after the notices sent to
  # it before. The coordinator's own state is looked at because list/1 leaves out windows
  # that are closing, and one of those can have an open waiting for it.
  defp settle(windows, last, rounds \\ 0) do
    entries = Map.values(:sys.get_state(windows).windows)
    listed = Windows.list(windows)
    native = Fake.windows()

    cond do
      settled?(entries, listed, native) and native == last -> :ok
      rounds > 100_000 -> flunk("the windows never settled: #{inspect({entries, native})}")
      true -> settle(windows, native, rounds + 1)
    end
  end

  defp settled?(entries, listed, native) do
    Enum.all?(entries, &(&1.status == :open and &1.asks == %{})) and
      length(entries) == length(listed) and
      Enum.all?(listed, &(&1.status == :ok and &1.async_count == 0)) and
      Enum.all?(native, fn {_id, window} -> window.queued == 0 end) and
      Enum.all?(entries, &up_to_date?(&1.pid))
  end

  # The native side has the window's newest tree.
  defp up_to_date?(pid) do
    not :sys.get_state(pid).send_due?
  catch
    :exit, _it_ended -> false
  end

  # What the coordinator was sent that isn't about opening, closing or restarting.
  defp unexpected(windows) do
    receive do
      {:trace, ^windows, :receive, message} ->
        if lifecycle?(message), do: unexpected(windows), else: [message | unexpected(windows)]
    after
      0 -> []
    end
  end

  @from_windows [
    :hob_window_opened,
    :hob_window_failed,
    :hob_window_closed,
    :hob_window_request,
    :hob_close_clicked,
    :hob_close_asked,
    :hob_close_refused,
    :hob_window_crashed,
    :hob_close_request,
    :hob_focus,
    :hob_tasks_ended,
    :EXIT
  ]
  @from_itself [:close_timeout, :unanswered, :kill, :ack]
  @from_this_test [:system]

  # How a trace shows a `receive` that timed out; nothing was sent.
  defp lifecycle?(:timeout), do: true
  defp lifecycle?({:"$gen_call", _from, request}), do: request == :list or is_tuple(request)
  defp lifecycle?({:DOWN, _monitor, :process, _pid, _reason}), do: true
  # Answers to its own calls to the native side.
  defp lifecycle?({[:alias | _reference], _reply}), do: true
  defp lifecycle?({reference, _reply}) when is_reference(reference), do: true

  defp lifecycle?(message),
    do: elem(message, 0) in (@from_windows ++ @from_itself ++ @from_this_test)

  defp flush do
    receive do
      _message -> flush()
    after
      0 -> :ok
    end
  end

  # ── Helpers ───────────────────────────────────────────────────────────────

  defp count(socket), do: Socket.update(socket, :count, &(&1 + 1))

  # Holds the window's process until the test sends it `:go`.
  defp block(test, socket) do
    send(test, {:blocked, self()})

    receive do
      :go -> socket
    end
  end

  defp messages do
    {:messages, messages} = Process.info(self(), :messages)
    messages
  end

  # Kills the process and returns once the window is open again with another.
  defp crash(windows, id, pid) do
    Process.exit(pid, :kill)

    await(fn ->
      Enum.any?(Windows.list(windows), &(&1.id == id and &1.status == :ok and &1.pid != pid))
    end)
  end

  # The same while another window is busy, which would hold up list/1.
  defp crash_beside(windows, id, pid) do
    Process.exit(pid, :kill)

    await(fn ->
      entry = :sys.get_state(windows).windows[id]
      entry.pid != pid and entry.status == :open
    end)
  end

  # For what no message tells. Each try is a call into the process it is about, so it waits
  # for that process to get there rather than for time to pass.
  defp await(condition, tries \\ 100_000) do
    cond do
      condition.() -> :ok
      tries == 0 -> flunk("it never happened")
      true -> await(condition, tries - 1)
    end
  end

  # What open/5 calls with, for a request whose place in the queue matters.
  defp open_request(name, args) do
    {:open, %{name: name, module: Scripted, args: args, options: Options.new!([])}}
  end

  defp hang, do: Process.sleep(:infinity)

  defp state(windows, name), do: Enum.find(Windows.list(windows), &(&1.name == name))
  defp focused(windows), do: Enum.find_value(Windows.list(windows), &(&1.focused && &1.name))
end

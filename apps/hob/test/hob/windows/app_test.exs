defmodule Hob.Windows.AppTest do
  # The native side for tests and the app's config are one for all.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Hob.Application.Identity
  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Windows

  defmodule Notes do
    use Hob.Windows, otp_app: :notes_of_app_test, name: "My notes", id: "org.notes.app"
  end

  defmodule NoId do
    use Hob.Windows, otp_app: :my_notes
  end

  setup do
    start_supervised!({Fake, subscriber: self()})
    Application.put_env(:notes_of_app_test, Notes, native: Fake)
    on_exit(fn -> Application.delete_env(:notes_of_app_test, Notes) end)
  end

  defp names(windows), do: windows |> Windows.list() |> Enum.map(& &1.name)

  # How `start_link/1` ends in a supervisor, which traps exits.
  defp start(opts) do
    Process.flag(:trap_exit, true)
    Notes.start_link(opts)
  end

  describe "a module with use Hob.Windows" do
    test "runs under its own name, and has the functions" do
      pid = start_supervised!(Notes)
      assert Process.whereis(Notes) == pid
      assert {:ok, id, window} = Notes.open(:main, Scripted, %{count: 1}, title: "One")
      assert Notes.whereis(:main) == window
      assert [%{id: ^id, name: :main, title: "One", assigns: %{count: 1}}] = Notes.list()
      assert Notes.focus(:main) == :ok
      assert Notes.set_ui_scale(2) == :ok
      assert Notes.set_appearance(:dark) == :ok
      assert Notes.appearance() == %{chosen: :dark, drawn: :dark}
      assert Notes.close(:main) == :ok
      assert Notes.list() == []
    end

    test "has every function of Hob.Windows that takes the windows" do
      # `observe/2` is for tools, and the rest takes no windows.
      others = [:__struct__, :child_spec, :observe, :record_restart, :start_link]
      callbacks = GenServer.behaviour_info(:callbacks)
      {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(Windows)
      hidden = for {{:function, name, arity}, _, _, :hidden, _} <- docs, do: {name, arity}

      ours =
        for {name, arity} <- Windows.__info__(:functions) -- (callbacks ++ hidden),
            name not in others and arity > 0,
            do: {name, arity - 1}

      assert {:open, 4} in ours
      assert ours -- Notes.__info__(:functions) == []
    end

    test "tells the native side who the app is before a window opens" do
      start_supervised!({Notes, open: [{:main, Scripted, %{count: 1}}]})
      app = %{module: Notes, name: "My notes", id: "org.notes.app", icon: nil}
      {:messages, messages} = Process.info(self(), :messages)
      told = for message <- messages, elem(message, 1) in [:identify, :open], do: message
      assert [{:hob_fake, :identify, ^app}, {:hob_fake, :open, _id, _frame, _drained}] = told
    end

    test "gives its name to the menus, unless :app_name does" do
      menus = fn _assigns -> [:help] end
      start_supervised!({Notes, open: [{:main, Scripted, %{menus: menus}}]})
      assert inspect(hd(Notes.list()).menus) =~ "My notes"
      stop_supervised!(Notes)

      options = [
        native: Fake,
        app: Notes,
        app_name: "Other",
        open: [{:main, Scripted, %{menus: menus}}]
      ]

      pid = start_supervised!({Windows, options})
      menus = inspect(hd(Windows.list(pid)).menus)
      assert menus =~ "Other"
      refute menus =~ "My notes"
    end

    test "says who the app is, for the mix tasks" do
      assert Hob.Application.identity(Notes) ==
               %Identity{id: "org.notes.app", name: "My notes", icon: nil}

      assert Hob.Application.identity(NoId) == nil
      assert Windows.App.of(NoId).name == "My Notes"
      assert Windows.App.of(String) == nil
      assert Windows.App.of(NoSuchModule) == nil
    end

    test "what the supervisor gives wins over the config" do
      Application.put_env(:notes_of_app_test, Notes, native: Hob.Test.Native, max_restarts: 1)
      start_supervised!({Notes, native: Fake, open: [{:main, Scripted}]})
      assert_receive {:hob_fake, :open, _id, _frame, _drained}
    end

    test "refuses what it says itself" do
      for option <- [name: :other, app: NoId, app_name: "Other"] do
        assert_raise ArgumentError, ~r/takes no option/, fn -> Notes.child_spec([option]) end
      end
    end

    test "is checked when it is compiled" do
      for {options, message} <- [
            {[], ~r/needs the name of your app/},
            {[otp_app: "notes"], ~r/needs the name of your app/},
            {[otp_app: :notes, id: "notes"], ~r/reverse-DNS/},
            {[otp_app: :notes, name: :notes], ~r/name must be/},
            {[otp_app: :notes, icon: "icon.png"], ~r/icon must be/},
            {[otp_app: :notes, title: "Notes"], ~r/unknown options \[:title\]/}
          ] do
        assert_raise ArgumentError, message, fn -> Windows.App.new!(Wrong, options) end
      end

      code = "defmodule Hob.Windows.AppTest.Wrong do use Hob.Windows, name: 3 end"
      assert_raise ArgumentError, fn -> Code.compile_string(code) end
    end

    test "says so if the native side isn't there" do
      assert_raise ArgumentError, ~r/:native names no module that is there/, fn ->
        Notes.start_link(native: NoSuchNative)
      end
    end

    test "the log doesn't ask for an id in tests" do
      assert capture_log(fn -> start_supervised!({NoId, native: Fake, dev_warnings: true}) end) ==
               ""

      # But it says so otherwise, with this line.
      assert Windows.App.line_with_id(Windows.App.of(NoId)) ==
               ~s|use Hob.Windows, otp_app: :my_notes, id: "com.example.my-notes"|
    end

    test "starts all the same if the system refuses its name" do
      Fake.fail_identify({:error, :no})
      log = capture_log(fn -> start_supervised!({Notes, open: [{:main, Scripted}]}) end)
      assert log =~ "the system wasn't told who the app is"
      assert names(Notes) == [:main]
    end
  end

  describe ":open" do
    test "opens the windows in order, each as open/5 would" do
      start_supervised!(
        {Notes,
         open: [
           {:one, Scripted},
           {{:two, 2}, Scripted, %{count: 2}},
           {:three, Scripted, %{count: 3}, title: "Three"}
         ]}
      )

      assert [%{name: :one}, %{name: {:two, 2}, assigns: %{count: 2}}, three] = Notes.list()
      assert %{name: :three, title: "Three", assigns: %{count: 3}, focused: true} = three
    end

    test "opens them again after a crash of the coordinator, and no others" do
      start_supervised!({Notes, open: [{:main, Scripted, %{count: 1}}]})
      first = Notes.whereis(:main)
      {:ok, _id, _pid} = Notes.open(:later, Scripted)
      forget_opens()

      coordinator = Process.whereis(Notes)

      capture_log(fn ->
        Process.exit(coordinator, :kill)
        assert_receive {:hob_fake, :open, _id, _frame, _drained}, 2_000
      end)

      assert Process.whereis(Notes) != coordinator
      assert [%{name: :main, pid: pid, assigns: %{count: 1}}] = Notes.list()
      assert pid != first
      refute_received {:hob_fake, :open, _id, _frame, _drained}
    end

    test "after a crash Quit still waits for a task that outlives its window" do
      test = self()

      start_supervised!({Notes, on_quit: fn -> send(test, :quit) end, open: [{:main, Scripted}]})

      save = fn ->
        send(test, {:saving, self()})
        receive do: (:saved -> :ok)
      end

      start = &Hob.Socket.start_async(&1, :save, save, on_close: :finish)
      send(Notes.whereis(:main), {:run, start})
      assert_receive {:saving, task}
      forget_opens()

      capture_log(fn ->
        Process.exit(Process.whereis(Notes), :kill)
        assert_receive {:hob_fake, :open, _id, _frame, _drained}, 2_000
        :ok = Notes.quit()
        refute_receive :quit, 100
        send(task, :saved)
        assert_receive :quit
      end)
    end

    test "the error of a window that can't open is that of the start, and nothing stays" do
      mount = fn _socket -> raise "no database" end

      capture_log(fn ->
        assert {:error, reason} =
                 start(open: [{:main, Scripted}, {:bad, Scripted, %{mount: mount}}])

        assert inspect(reason) =~ "RuntimeError"
      end)

      assert Process.whereis(Notes) == nil
      assert for({_id, %{open?: true} = window} <- Fake.windows(), do: window) == []
      # It was the answer, not an exit signal.
      refute_received {:EXIT, _pid, _reason}
    end

    test "a window that closes itself in mount/2 is no error" do
      closes = fn socket -> {:ok, Hob.Socket.close_window(socket)} end
      start_supervised!({Notes, open: [{:gone, Scripted, %{mount: closes}}, {:main, Scripted}]})
      assert names(Notes) == [:main]
    end

    test "raises for what can't be a list of windows" do
      for {open, message} <- [
            {:main, ~r/must be a list/},
            {[Scripted], ~r/must be a list/},
            {[{:main, NoSuchModule}], ~r/no module that is there/},
            {[{:main, Scripted}, {:main, Scripted}], ~r/same name/},
            {[{3, Scripted}], ~r/name that can't be one/},
            {[{:main, Scripted, [title: "x"]}], ~r/arguments are a map/},
            {[{:main, Scripted, %{}, width: 3}], ~r/unknown options/}
          ] do
        assert_raise ArgumentError, message, fn -> Notes.start_link(open: open) end
      end
    end

    test "works without a module of the app's own" do
      pid = start_supervised!({Windows, native: Fake, open: [{:main, Scripted}]})
      assert names(pid) == [:main]
      refute_received {:hob_fake, :identify, _app}
    end
  end

  defp forget_opens do
    receive do
      {:hob_fake, :open, _id, _frame, _drained} -> forget_opens()
    after
      0 -> :ok
    end
  end

  describe "what people write for the first window" do
    test "Hob.Windows.open/1 and /2 say how it is opened, while compiling and when called" do
      for arguments <- ["Hob.Main", "Hob.Main, title: 1"] do
        {error, told} =
          Code.with_diagnostics(fn ->
            assert_raise ArgumentError, fn ->
              Code.eval_string(
                "defmodule Hob.ZZOpens do\ndef go, do: Hob.Windows.open(#{arguments})\nend"
              )

              apply(Hob.ZZOpens, :go, [])
            end
          end)

        :code.purge(Hob.ZZOpens)
        :code.delete(Hob.ZZOpens)
        assert error.message =~ "{MyApp.Windows, open: [{:main, MyApp.Main}]}"
        assert error.message =~ "use Hob.Windows, otp_app: :my_app"
        assert Enum.any?(told, &(&1.message =~ "open: [{:main, MyApp.Main}]"))
      end
    end

    test "start_link/1 without :native does too" do
      error = assert_raise ArgumentError, fn -> Hob.Windows.start_link([]) end
      assert error.message =~ "the option :native is required"
      assert error.message =~ "{MyApp.Windows, open: [{:main, MyApp.Main}]}"
    end
  end
end

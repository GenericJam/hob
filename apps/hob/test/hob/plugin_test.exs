defmodule Hob.PluginTest do
  # Not async: the activated plugins are the app's configuration.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Hob.TestSupport.PluginApps

  alias Hob.Plugin

  @moduletag :tmp_dir

  @clock """
  defmodule HobTestClock.Server do
    use GenServer
    def start_link(arg), do: GenServer.start_link(__MODULE__, arg, name: __MODULE__)
    def init(arg), do: {:ok, {arg, :ets.lookup(HobTestClock, :ready)}}
  end

  defmodule HobTestClock do
    @behaviour Hob.Plugin

    @impl true
    def on_start do
      :ets.new(__MODULE__, [:named_table])
      :ets.insert(__MODULE__, {:ready, Hob.Plugin.list()})
      :ok
    end
  end
  """

  @sound """
  defmodule HobTestSound do
    def on_start, do: {:error, :no_sound_card}
    def child_spec(_arg), do: raise("a plugin whose on_start failed has no children")
  end
  """

  setup do
    on_exit(fn ->
      Application.delete_env(:hob, :plugins)
      Application.delete_env(:hob, :plugin_start_timeout)
      :persistent_term.erase(Plugin)
    end)
  end

  defp activate(plugins), do: Application.put_env(:hob, :plugins, plugins)

  defp manifest(app, fields) do
    Map.merge(
      %{plugin_spec_version: 1, name: app, kind: :elixir, description: "Made for a test."},
      fields
    )
  end

  defp build_clock(dir) do
    fields = %{on_start: HobTestClock, supervised: [HobTestClock.Server]}
    build(dir, :hob_test_clock, @clock, manifest(:hob_test_clock, fields))
  end

  defp build_sound(dir) do
    fields = %{on_start: HobTestSound, supervised: [HobTestSound]}
    build(dir, :hob_test_sound, @sound, manifest(:hob_test_sound, fields))
  end

  # A plugin whose on_start is the expression `answer`.
  defp build_answer(dir, answer, fields) do
    source = """
    defmodule HobTestAnswer.Slow do
      def child_spec(_arg), do: %{id: __MODULE__, start: {__MODULE__, :start_link, []}}
      def start_link, do: Process.sleep(:infinity)
    end

    defmodule HobTestAnswer do
      def on_start do
        Process.register(self(), __MODULE__)
        #{answer}
      end
    end
    """

    fields = Map.put(fields, :on_start, HobTestAnswer)
    build(dir, :hob_test_answer, source, manifest(:hob_test_answer, fields))
    activate([:hob_test_answer])
  end

  describe "load/1" do
    test "reads what each application ships, without loading its code", %{tmp_dir: dir} do
      build_clock(dir)

      assert {:ok, [%{name: :hob_test_clock, on_start: HobTestClock}]} =
               Plugin.load([:hob_test_clock])

      refute :code.is_loaded(HobTestClock)
    end

    test "lists the problems of every plugin at once", %{tmp_dir: dir} do
      build(dir, :hob_test_bare, "", nil)
      build(dir, :hob_test_typo, "", manifest(:hob_test_typo, %{colour: "red"}))
      build_clock(dir)

      assert {:error, problems} =
               Plugin.load([
                 :hob_test_bare,
                 :hob_test_typo,
                 :hob_test_clock,
                 :hob_test_gone,
                 :hob_test_clock
               ])

      assert ["hob_test_bare: can't read " <> _path, typo, gone, twice] = problems
      assert typo == "hob_test_typo: :colour isn't a field of a manifest"
      assert gone == "hob_test_gone: isn't installed: is it in deps?"
      assert twice == "hob_test_clock: is activated twice"
    end

    test "two plugins can't offer the same surface or disagree about the package", %{tmp_dir: dir} do
      for {app, value} <- [hob_test_b: false, hob_test_a: true] do
        module = Module.concat([Macro.camelize("#{app}")])

        fields = %{
          kind: :surface,
          surfaces: [%{name: "plot", module: module}],
          packaging: %{macos: %{entitlements: %{"sandbox" => value}}}
        }

        build(dir, app, "defmodule #{inspect(module)}, do: nil", manifest(app, fields))
        assert {:ok, [_alone]} = Plugin.load([app])
      end

      assert Plugin.load([:hob_test_b, :hob_test_a]) ==
               {:error,
                [
                  "the surface \"plot\" is offered more than once: hob_test_a, hob_test_b",
                  "plugins disagree about the entitlement sandbox: " <>
                    ":hob_test_a wants true, :hob_test_b wants false"
                ]}
    end

    test "says what is wrong with the configuration itself" do
      for wrong <- [:hob_test_clock, ["hob_test_clock"], [:hob_test_clock | :x]] do
        assert {:error, ["config :hob, :plugins must be a list" <> _rest]} = Plugin.load(wrong)
      end
    end
  end

  describe "a running app" do
    test "an installed plugin does nothing until it is activated", %{tmp_dir: dir} do
      build_clock(dir)
      start_supervised!(Plugin)

      assert Plugin.list() == []
      refute :code.is_loaded(HobTestClock)
    end

    test "runs on_start once, then the supervised children, and lists the plugin", %{tmp_dir: dir} do
      build_clock(dir)
      activate([:hob_test_clock])
      assert Plugin.list() == []
      start_supervised!(Plugin)

      # The server read the table that on_start made, and on_start could call list/0.
      assert {[], [ready: []]} = :sys.get_state(HobTestClock.Server)

      assert [entry] = Plugin.list()

      assert entry == %{
               name: :hob_test_clock,
               version: "1.2.3",
               kind: :elixir,
               description: "Made for a test.",
               nifs: [],
               surfaces: [],
               selftest: nil,
               status: :running,
               error: nil
             }

      assert %{"name" => "hob_test_clock"} = entry |> JSON.encode!() |> JSON.decode!()
    end

    test "a plugin that fails to start is listed with why, and the others run", %{tmp_dir: dir} do
      build_sound(dir)
      build_clock(dir)
      activate([:hob_test_sound, :hob_test_clock])

      log = capture_log(fn -> start_supervised!(Plugin) end)

      assert log =~ "the plugin hob_test_sound didn't start"
      assert [%{status: :failed, error: error}, %{status: :running, error: nil}] = Plugin.list()
      assert error == "on_start/0 answered {:error, :no_sound_card}"
      assert Process.whereis(HobTestClock.Server)
    end

    test "an answer of on_start that isn't one is named in one sentence", %{tmp_dir: dir} do
      build_answer(dir, ":bad", %{})
      capture_log(fn -> start_supervised!(Plugin) end)

      assert [%{status: :failed, error: error}] = Plugin.list()
      assert error == "on_start/0 must answer :ok or {:error, reason}, got :bad"
    end

    test "a plugin that hangs while it starts is given up, and the app and the others start", %{
      tmp_dir: dir
    } do
      build_clock(dir)

      for {source, fields} <- [
            {"Process.sleep(:infinity)", %{}},
            # In a child, after on_start.
            {":ok", %{supervised: [HobTestAnswer.Slow]}}
          ] do
        build_answer(dir, source, fields)
        activate([:hob_test_answer, :hob_test_clock])
        Application.put_env(:hob, :plugin_start_timeout, 100)

        log = capture_log(fn -> start_supervised!(Plugin) end)
        assert [%{status: :failed, error: error}, %{status: :running}] = Plugin.list()
        assert error == "it hadn't started after 100 ms, so hob stopped it"
        assert log =~ "the plugin hob_test_answer didn't start: it hadn't started after 100 ms"
        refute Process.whereis(HobTestAnswer)
        :ok = stop_supervised(Plugin)
      end
    end

    test "the time limit is for starting: a plugin that started is left alone", %{tmp_dir: dir} do
      build_clock(dir)
      activate([:hob_test_clock])
      Application.put_env(:hob, :plugin_start_timeout, 100)
      start_supervised!(Plugin)
      ref = Process.monitor(HobTestClock.Server)
      refute_receive {:DOWN, ^ref, :process, _server, _reason}, 300
    end

    test "on_start never sees the plugins of an earlier run", %{tmp_dir: dir} do
      build_clock(dir)
      activate([:hob_test_clock])

      for _run <- 1..2 do
        start_supervised!(Plugin)
        assert {[], [ready: []]} = :sys.get_state(HobTestClock.Server)
        :ok = stop_supervised(Plugin)
      end
    end

    test "a plugin that keeps crashing stops alone", %{tmp_dir: dir} do
      build_clock(dir)
      activate([:hob_test_clock])
      plugins = start_supervised!(Plugin)
      [{_id, supervisor, _type, _modules}] = Supervisor.which_children(plugins)
      gone = Process.monitor(supervisor)

      capture_log(fn ->
        crash_until_gone(gone)
      end)

      assert [%{status: :stopped}] = Plugin.list()
      # Not started again, which would crash until the app went down with it.
      assert Supervisor.which_children(plugins) == []
    end

    test "a problem in a manifest stops the app from starting and says why", %{tmp_dir: dir} do
      build(dir, :hob_test_typo, "", manifest(:hob_test_typo, %{colour: "red"}))
      activate([:hob_test_typo])

      assert Plugin.start_link() ==
               {:error, {:plugins, ["hob_test_typo: :colour isn't a field of a manifest"]}}
    end

    test "plugins start in the order they are activated in, again after a restart", %{
      tmp_dir: dir
    } do
      for app <- [:hob_test_a, :hob_test_b] do
        module = Module.concat([Macro.camelize("#{app}")])

        source = """
        defmodule #{inspect(module)} do
          def on_start, do: Hob.PluginTest.started(#{inspect(app)})
        end
        """

        build(dir, app, source, manifest(app, %{on_start: module}))
      end

      Process.register(self(), __MODULE__)
      activate([:hob_test_b, :hob_test_a])
      first = start_supervised!(Plugin)
      assert started_so_far() == [:hob_test_b, :hob_test_a]

      :ok = stop_supervised(Plugin)
      assert [%{status: :stopped}, %{status: :stopped}] = Plugin.list()

      refute start_supervised!(Plugin) == first
      assert started_so_far() == [:hob_test_b, :hob_test_a]
      assert [%{status: :running}, %{status: :running}] = Plugin.list()
    end
  end

  @doc false
  def started(app) do
    send(__MODULE__, {:started, app})
    :ok
  end

  defp started_so_far do
    receive do
      {:started, app} -> [app | started_so_far()]
    after
      0 -> []
    end
  end

  # Kills the server each time it is back, until its supervisor gives up.
  defp crash_until_gone(gone) do
    if server = Process.whereis(HobTestClock.Server) do
      ref = Process.monitor(server)
      Process.exit(server, :kill)
      assert_receive {:DOWN, ^ref, :process, ^server, _reason}
    end

    receive do
      {:DOWN, ^gone, :process, _pid, _reason} -> :ok
    after
      0 -> crash_until_gone(gone)
    end
  end
end

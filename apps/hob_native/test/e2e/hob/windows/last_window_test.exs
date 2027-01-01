defmodule Hob.Windows.LastWindowE2ETest do
  # The app ends, so it is a VM of its own.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.OwnVM
  alias Hob.TestSupport.Desktop.Told
  alias Hob.Windows

  @app """
  defmodule Main do
    use Hob.Window, title: "the last one"

    import Hob.Socket

    @impl Hob.Window
    def render(_assigns), do: %Hob.Element{type: :div, attrs: [id: "all"]}

    @impl Hob.Window
    def handle_close(socket) do
      save = fn ->
        Process.sleep(300)
        IO.puts("saved")
      end

      {:close, start_async(socket, :save, save, on_close: :finish)}
    end

    @impl Hob.Window
    def handle_async(:save, _outcome, socket), do: {:noreply, socket}
  end

  # As an app does it: the supervisor of a permanent application.
  defmodule App do
    use Application

    @impl Application
    def start(_type, _args) do
      windows = {Hob.Windows, native: Hob.Native.GPUI, on_last_window_closed: :quit, open: [{:main, Main}]}
      Supervisor.start_link([windows], strategy: :one_for_one)
    end

    @impl Application
    def stop(_state), do: IO.puts("stopped")
  end

  {:ok, _apps} = Application.ensure_all_started(:hob)
  :ok = :application.load({:application, :last, mod: {App, []}, vsn: ~c"1"})
  {:ok, _apps} = Application.ensure_all_started(:last, :permanent)
  """

  defp said(output),
    do: for(line <- String.split(output, "\n"), line in ~w(saved stopped), do: line)

  test "in a test run, in whatever Mix environment, it isn't the end", %{windows: windows} do
    :ok = Windows.observe(windows, self())
    {:ok, _id, _pid} = open(windows, :only, Told, %{tag: :a, stay: false})
    :ok = Windows.close(windows, :only)
    assert_receive :hob_last_window_closed, 5_000
    # The answer comes after all it has told.
    assert Windows.list(windows) == []
    refute_received {:hob_quit_ended, :quit}
  end

  @tag x11()
  test "the user closes it, and the app ends once all is saved" do
    app = Task.async(fn -> OwnVM.run!(@app <> "Process.sleep(:infinity)") end)
    Linux.close_window!(Linux.window_id!("the last one"))
    output = Task.await(app, 60_000)
    assert said(output) == ["saved", "stopped"], output
  end

  # An app in the tray, whose data can't be read.
  @tray """
  defmodule Tray.Repo do
    use Ecto.Repo, otp_app: :hob, adapter: Ecto.Adapters.SQLite3

    @impl Ecto.Repo
    def init(_type, config), do: {:ok, Hob.Storage.repo_config(__MODULE__, config)}
  end

  defmodule Tray.Windows do
    use Hob.Windows, otp_app: :tray, name: "Tray"
  end

  for app <- [:hob, :ecto_sqlite3], do: {:ok, _apps} = Application.ensure_all_started(app)
  Application.put_env(:tray, Tray.Windows, on_last_window_closed: :stay)
  database = Hob.Storage.database_path(:hob)
  File.mkdir_p!(Path.dirname(database))
  File.write!(database, String.duplicate("not a database ", 500))
  storage = {Hob.Storage, repo: Tray.Repo, windows: Tray.Windows, migrations_path: "none"}
  IO.puts("starts with damaged data")
  {:ok, _pid} = Supervisor.start_link([storage], strategy: :one_for_one)
  Process.sleep(:infinity)
  """

  @tag x11()
  @tag :tmp_dir
  test "the window of Hob.Storage is the last one also for an app that stays without windows",
       %{tmp_dir: tmp_dir} do
    app = Task.async(fn -> OwnVM.run!(@tray, [{"HOB_HOME", tmp_dir}]) end)
    Linux.close_window!(Linux.window_id!("Problem with your data"))
    # It comes only if the app ends, and with status 0.
    assert Task.await(app, 60_000) =~ "starts with damaged data"
  end

  @tag x11()
  test "after one that crashed too often the exit status is 1" do
    script = """
    [windows] = for {pid, _} <- Registry.lookup(Hob.Windows.Running, :windows), do: pid

    crash = fn crash ->
      with pid when is_pid(pid) <- Hob.Windows.whereis(windows, :main), do: Process.exit(pid, :kill)
      crash.(crash)
    end

    # The sixth time is one too many. Then `windows` is gone, which ends this process.
    spawn(fn -> crash.(crash) end)
    Process.sleep(:infinity)
    """

    output = OwnVM.run!(@app <> script, [], 1)
    assert output =~ "crashed after 5 restarts"
    assert said(output) == ["stopped"], output
  end
end

defmodule Hob.Windows.StorageE2ETest do
  # `{Hob.Storage, ...}` with real windows. `Hob.Storage.StartTest` has the rest, without a screen.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Storage
  alias Hob.Storage.Files
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  defmodule Notes do
    use Hob.Windows, otp_app: :notes_of_e2e, name: "Notes"
  end

  defmodule Repo do
    use Ecto.Repo, otp_app: :hob, adapter: Ecto.Adapters.SQLite3

    @impl Ecto.Repo
    def init(_type, config), do: {:ok, Hob.Storage.repo_config(__MODULE__, config)}
  end

  defmodule Main do
    use Hob.Window, title: "All my notes"

    @impl Hob.Window
    def render(assigns),
      do: ~HOB[<div id="page" class="w-full h-full bg-background"><text>Notes</text></div>]
  end

  @moduletag :tmp_dir

  # The one of `WindowCase` has the screen.
  setup %{tmp_dir: tmp_dir} do
    stop_supervised!(Windows)
    follow_system_at_exit()
    System.put_env("HOB_HOME", tmp_dir)
    database = Storage.database_path(:hob)
    File.mkdir_p!(Path.dirname(database))
    migrations = Path.join(tmp_dir, "migrations")
    File.mkdir_p!(migrations)

    on_exit(fn ->
      Files.leave(%{database: database})
      System.delete_env("HOB_HOME")
    end)

    %{database: database, migrations: migrations}
  end

  defp start!(migrations) do
    children = [
      repo: Repo,
      windows: Notes,
      migrations_path: migrations,
      then: [{Notes, open: [{:main, Main}]}]
    ]

    start_supervised!({Storage, children})
  end

  @tag x11()
  test "the window says what is wrong, and a key later the app's own is there", context do
    File.write!(context.database, String.duplicate("not a database ", 500))
    start!(context.migrations)
    problem = Linux.window_id!("Problem with your data")
    [%{id: id}] = Notes.list()
    runtime = await_drawn(id)

    for {mode, as_expected?} <- [light: &(&1 > 200), dark: &(&1 < 60)] do
      :ok = Notes.set_appearance(mode)
      assert eventually(fn -> id |> pixel({2.0, 2.0}) |> elem(0) |> as_expected?.() end)
      picture(runtime, id, mode)
    end

    Linux.key!(problem, "Tab")
    Linux.key!(problem, "space")
    assert Linux.window_id!("All my notes")
    assert eventually(fn -> gone?("Problem with your data") end)
    assert [%{name: :main}] = Notes.list()
  end

  # With no option: on a screen it comes after a second.
  @tag x11()
  test "an update that takes longer than a second is shown until it is done", context do
    File.write!(Path.join(context.migrations, "1_slow.exs"), """
    defmodule Hob.Windows.StorageE2ETest.Slow do
      use Ecto.Migration
      def up, do: Process.sleep(4_000)
    end
    """)

    start!(context.migrations)
    assert Linux.window_id!("Updating your data")
    [%{id: id}] = Notes.list()
    picture(await_drawn(id), id, :update)
    assert Linux.window_id!("All my notes")
    assert eventually(fn -> gone?("Updating your data") end)
    assert [%{name: :main}] = Notes.list()
  end

  # For a look at it, with HOB_PICTURES=/a/folder.
  defp picture(runtime, id, mode) do
    if folder = System.get_env("HOB_PICTURES") do
      {:ok, %{png: png}} = Backend.capture_window(runtime, id, [0.0, 0.0, 600.0, 420.0])
      File.write!(Path.join(folder, "storage-#{mode}.png"), png)
    end
  end
end

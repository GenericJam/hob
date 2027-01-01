defmodule Hob.TestSupport.OtherCopy.Scripts do
  @moduledoc false

  # What `Hob.TestSupport.OtherCopy` runs. These functions run in the other BEAM.

  alias Hob.Settings
  alias Hob.Storage
  alias Hob.TestSupport.TestRepo

  @spec run(atom(), [term()]) :: term()
  def run(script, args) do
    {:ok, _} = Application.ensure_all_started([:logger, :ecto_sqlite3])
    Logger.configure(level: :error)
    Application.put_env(:hob, :repo, TestRepo)
    say({:started, System.pid()})
    apply(__MODULE__, script, args)
  end

  @doc "Starts as an app does, all at the word go: migrate, start the repo, save settings."
  @spec start_app(String.t(), String.t(), pos_integer()) :: :ok
  def start_app(migrations, name, settings) do
    say(:ready)
    wait()
    say(Storage.migrate(TestRepo, migrations_path: migrations))
    {:ok, _} = TestRepo.start_link()
    {:ok, _} = Settings.start_link()
    for n <- 1..settings//1, do: :ok = Settings.put("#{name}-#{n}", {name, n})
    :ok = Settings.flush()
    say(:done)
  end

  @spec migrate(String.t(), keyword()) :: :ok
  def migrate(migrations, repo_config \\ []) do
    Application.put_env(:hob, TestRepo, repo_config)
    say(Storage.migrate(TestRepo, migrations_path: migrations))
  end

  @doc "Goes back to the copy at the word go, as the older version of the app."
  @spec restore(String.t()) :: :ok
  def restore(migrations) do
    {:error, problem} = Storage.migrate(TestRepo, migrations_path: migrations)
    say(:ready)
    wait()
    say(Storage.solve(TestRepo, problem, :restore, migrations_path: migrations))
  end

  @doc "Stays between the update and the start of the repo until it is killed."
  @spec migrate_and_wait(String.t()) :: :ok
  def migrate_and_wait(migrations) do
    migrate(migrations)
    wait()
  end

  @doc "Saves pairs of rows, each pair in a transaction, until told to stop."
  @spec write_pairs() :: :ok
  def write_pairs do
    {:ok, _} = TestRepo.start_link()
    stop = Task.async(&wait/0)
    say(:ready)
    say({:written, write_pairs(stop, 0)})
  end

  defp write_pairs(stop, written) do
    if written == 20, do: say(:writing)

    if Task.yield(stop, 0) do
      written
    else
      {:ok, _} =
        TestRepo.transaction(fn ->
          TestRepo.query!("INSERT INTO pairs (half) VALUES (1)", [], log: false)
          TestRepo.query!("INSERT INTO pairs (half) VALUES (2)", [], log: false)
        end)

      write_pairs(stop, written + 2)
    end
  end

  @doc """
  A program that isn't hob: it saves numbers in the table `notes` with one connection, each in a
  transaction that takes a few milliseconds, until it can't. Then it says which are saved, and why it stopped.
  """
  @spec write_notes(String.t()) :: :ok
  def write_notes(database) do
    {:ok, db} = Exqlite.Sqlite3.open(database)
    :ok = Exqlite.Sqlite3.set_busy_timeout(db, 10_000)
    say(write_notes(db, 100))
    :ok = Exqlite.Sqlite3.close(db)
    say(:closed)
  end

  defp write_notes(db, number) do
    if number == 110, do: say(:writing)

    with :ok <-
           Exqlite.Sqlite3.execute(db, "BEGIN IMMEDIATE; INSERT INTO notes VALUES (#{number})"),
         :ok <- Process.sleep(5),
         :ok <- Exqlite.Sqlite3.execute(db, "COMMIT") do
      Process.sleep(5)
      write_notes(db, number + 1)
    else
      {:error, reason} -> {:stopped, Enum.to_list(100..(number - 1)), reason}
    end
  end

  @doc "Reads a setting the way an app started with Mix does, with most modules not loaded."
  @spec get_with(atom(), String.t()) :: :ok
  def get_with(app, key) do
    :ok = Application.load(app)
    {:ok, _} = TestRepo.start_link()
    {:ok, _} = Settings.start_link()
    # On a busy machine loading all the modules can take longer than the 5 seconds get/2 waits.
    :ok = Settings.flush()
    say(Settings.get(key, :missing))
  end

  @spec put(String.t(), module(), atom()) :: :ok
  def put(key, module, function) do
    {:ok, _} = TestRepo.start_link()
    {:ok, _} = Settings.start_link()
    :ok = Settings.put(key, apply(module, function, []))
    say(Settings.flush())
  end

  @doc "Where the app keeps its data when nothing says otherwise. Mix isn't running here."
  @spec data_folder() :: :ok
  def data_folder do
    System.delete_env("HOB_HOME")
    say(Hob.Paths.data(:demo, create: false))
  end

  @doc "Says a term to the copy that started this one."
  @spec say(term()) :: :ok
  def say(term), do: IO.puts("@" <> Base.encode64(:erlang.term_to_binary(term)))

  @doc "Waits for the word go. Stops when the copy that started this one is gone."
  @spec wait() :: :ok
  def wait do
    case IO.read(:line) do
      "go\n" -> :ok
      _gone -> System.halt(1)
    end
  end
end

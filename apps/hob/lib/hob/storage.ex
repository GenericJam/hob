defmodule Hob.Storage do
  @moduledoc """
  Where the app's database is, how it is opened, and how it is updated when the app starts.

  Needs the optional dependency `:ecto_sqlite3`. In the app's list of children:

      {Hob.Storage,
       repo: Notes.Repo,
       windows: Notes.Windows,
       then: [{Notes.Windows, open: [{:main, Notes.Window}]}]}

  This updates the database, and starts the repo and then the children in `then:`. If the data can't
  be used, it opens a window that says why, with a button for each thing the person can do, and
  starts the rest once that is solved. `child_spec/1` has the options.

  What may surprise:

    * An update is all or nothing. `migrate/2` first runs the pending migrations on a copy of the
      database, and touches the database itself only if all of them succeed there. Then it runs
      them again, in one transaction, so a crash or a full disk in the middle of an update leaves
      no trace either. So every migration runs twice, and what one does outside the database, such
      as sending a request or moving a file, is done twice, or once for an update that fails.
    * The transaction is also around migrations with `@disable_ddl_transaction true`. `VACUUM` and
      changing the journal mode don't work in one.
    * Foreign keys aren't enforced while migrations run, and are checked at the end. SQLite can't
      change a column, so tables are rebuilt, and dropping the old table would delete all rows
      that belong to it with `on_delete: :delete_all`. A migration that deletes rows has to
      delete what belongs to them too.
    * An update needs free space for a copy of the database and for what the migrations write, and
      takes a little over twice as long as the migrations.
    * A desktop app can be started twice, and Ecto takes no lock for migrations on SQLite.
      `migrate/2` takes one, on `app.db.migrate.lock` beside the database, and keeps a part of it
      until the app ends, so that no other copy replaces the database meanwhile. That file is never
      deleted: a copy of the app waiting for the old file and one opening a new file would
      both get the lock.
    * A copy of the app that is already running isn't stopped for an update. If it is an older
      version, it goes on with the migrated database. It can't write while the update runs, and
      gets an error if that takes longer than its `:busy_timeout`.
    * Don't touch `app.db` with `File` while the app runs, not even to copy it. On Linux and macOS a
      process that closes a file gives up all its locks on it, SQLite's included. To copy it, use
      `MyApp.Repo.query("VACUUM INTO ?", [path])`.
    * hob's own table, `hob_settings`, is not a migration. It has no version number and never
      appears in `schema_migrations`.
  """

  alias Ecto.Adapters.SQL.Sandbox
  alias Hob.Storage.Files
  alias Hob.Storage.Problem

  # An app without a database compiles hob without these.
  @compile {:no_warn_undefined, [Ecto.Migrator, Ecto.MigrationError, Ecto.Adapters.SQL.Sandbox]}

  @dangling_rows "PRAGMA foreign_key_check"

  @type opt ::
          {:migrations_path, String.t()}
          | {:on_step, (step :: pos_integer(), steps :: pos_integer() -> term())}
  @type result ::
          {:ok, %{migrated: [version :: integer()], copy: String.t() | nil}}
          | {:error, Problem.t()}

  @doc """
  The app's data and everything that needs it, as one child of the app's supervisor.

    * `:repo` - the app's repo. Don't start it anywhere else.
    * `:windows` - the app's module with `use Hob.Windows`, for the window that shows a problem.
    * `:then` - the children that need the data, in order, the app's windows among them. They end in
      the reverse order, the windows before the repo, with the last settings saved in between.
    * `:texts` - a function that gets the `Hob.Storage.Problem` and returns it with other words in
      `:title`, `:text`, the labels of `:choices` and `:words`, all that the window says. If it raises, or returns something else, the window has hob's own
      words, and the log says so.
    * `:migrations_path` - as for `migrate/2`.
    * `:show_update_after` - how many milliseconds an update takes before a window says "Your data is being
      updated", 1,000 by default. Without a screen, as in tests, the default is `:infinity`.

  A child that crashes is started again alone, the repo too: the windows stay, and a query fails for a
  moment. Children that must start again together go under a supervisor of their own.

  The supervisor goes on once the app's children run, or the window with the problem or of a long update is
  open. So what comes after this child in the app's own list can start before the data can be used: whatever
  needs it belongs in `:then`. If one
  of the app's children can't start, that is no problem with the data, and the app doesn't start.

  While there is a problem `:windows` runs with that one window only. Options that both need, such as
  its colours, belong in the app's config for that module, not in `then:`.

  A choice goes on if the window crashes. If the person closes the window meanwhile, it stays, says
  that the app closes when this is done, and then quits the app.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts), do: Hob.Storage.Start.child_spec(opts)

  @doc "The app's database: `app.db` in `Hob.Paths.data/2`. The folder isn't made here."
  @spec database_path(Hob.Paths.app()) :: String.t()
  def database_path(app), do: Path.join(Hob.Paths.data(app, create: false), "app.db")

  @doc """
  The SQLite options hob uses, for an app that may be started twice.

    * `journal_mode: :wal` - one copy of the app can read while the other writes. SQLite
      doesn't support this mode for a database shared by several computers over a network.
    * `busy_timeout: 5_000` - only one can write at a time; the other waits up to 5 seconds for
      its turn instead of failing at once.
    * `default_transaction_mode: :immediate` - a transaction takes its turn to write when it
      begins. One that reads first and then writes would fail at once, without waiting, if the
      other copy had written in between.
    * `foreign_keys: :on` - SQLite checks references only when told to, on every connection.
    * `synchronous: :normal` - a crash of the app loses nothing that was saved. A power cut
      can lose the last moments, but doesn't damage the database.
    * `pool_size: 2` - with one connection, as in mob, a process waiting for its turn to write
      would keep all others from reading until it had it.
  """
  @spec default_options() :: keyword()
  def default_options do
    [
      journal_mode: :wal,
      busy_timeout: 5_000,
      default_transaction_mode: :immediate,
      foreign_keys: :on,
      synchronous: :normal,
      pool_size: 2
    ]
  end

  @doc """
  The config of the app's repo, for its `init/2`:

      def init(_type, config), do: {:ok, Hob.Storage.repo_config(__MODULE__, config)}

  It is `default_options/0` with `:database` from `database_path/1`. What the app itself says
  wins, in its config files or where it starts the repo, `:database` included.
  """
  @spec repo_config(module(), keyword()) :: keyword()
  def repo_config(repo, config) do
    app = Keyword.fetch!(config, :otp_app)
    asked_for = Application.get_env(app, repo, [])[:pool_size]

    # Ecto has put in 10 connections of its own accord.
    config =
      if config[:pool_size] == 10 and asked_for == nil,
        do: Keyword.delete(config, :pool_size),
        else: config

    # Exqlite can't do with it.
    config =
      if config[:busy_timeout] == nil, do: Keyword.delete(config, :busy_timeout), else: config

    Keyword.merge([database: database_path(app)] ++ default_options(), config)
  end

  @doc """
  Brings the database up to date. `{Hob.Storage, ...}` in the app's children does this. Call it only
  for a start of your own, before the repo is started.

  If there are migrations to run it makes a copy of the database, in the folder `backups` beside
  it, and tries them there first. If it all works, the database is updated too, and the copy, as
  it was before, is kept. Copies of the last 3 versions are kept, and older ones are deleted
  earlier if there is no room for a new one. A database with nothing in it isn't copied, so
  `:copy` can be `nil`.

  Copies of the app that start at the same time do this one after the other, and the later ones
  find nothing left to do.

  If it fails, the database is as it was, and the app has to open all the same, with a window
  that shows the `Hob.Storage.Problem` and calls `solve/4`.

  The migrations are the repo's own, in `priv/repo/migrations`, unless `:migrations_path` says
  otherwise. `:on_step` is called in the middle of the update, before each migration, with its number and how
  many there are. Each counts twice, for the copy and for the database, unless that is new.
  """
  @spec migrate(module(), [opt()]) :: result()
  def migrate(repo, opts \\ []) when is_atom(repo) do
    place = repo |> place!(opts) |> Map.put(:on_step, opts[:on_step])
    used_already? = Files.entered?(place)

    # From here on no other copy of the app replaces the database, until this one ends. Ending is
    # the only sign there is that its repo no longer uses the file.
    result =
      with :ok <- Files.enter(place),
           :ok <- Files.finish_replacing(place),
           do: migrate_place(place)

    if match?({:error, _reason}, result) and not used_already?, do: Files.leave(place)
    or_problem(result, place)
  end

  @doc """
  Does what the person chose, one of the problem's `:choices`, and then migrates again. Returns
  what `migrate/2` does: the app can go on, or there is a problem still.

    * `:retry` - nothing but migrate.
    * `:restore` - puts `problem.copy` in the place of the database.
    * `:start_empty` - puts nothing in its place.

  The database that is replaced goes to `problem.backups`, as `app-replaced-` with the time, and
  hob never deletes it there.

  The window with the problem may have been open for a while. Nothing is replaced if the problem
  has solved itself, or while another copy of the app uses the database. Then that one has to be
  closed first, and the problem is `:busy`.
  """
  @spec solve(module(), Problem.t(), Problem.choice(), [opt()]) :: result()
  def solve(repo, problem, choice, opts \\ [])

  def solve(repo, %Problem{}, :retry, opts), do: migrate(repo, opts)

  def solve(repo, %Problem{copy: %{path: copy}} = problem, :restore, opts),
    do: replace(repo, problem, copy, opts)

  def solve(repo, %Problem{} = problem, :start_empty, opts), do: replace(repo, problem, nil, opts)

  defp replace(repo, problem, copy, opts) do
    place = place!(repo, opts)

    case replace_alone(place, problem, copy) do
      :ok -> migrate(repo, opts)
      error -> or_problem(error, place)
    end
  end

  defp replace_alone(place, problem, copy) do
    # Used means that this copy of the app has solved it, by an earlier click.
    if Files.entered?(place),
      do: :ok,
      else: Files.alone(place, fn -> replace_if_needed(place, problem, copy) end)
  end

  defp replace_if_needed(place, problem, copy) do
    with true <- still?(problem, place),
         :ok <- if(copy, do: Files.whole(copy, place), else: :ok) do
      Files.replace(place, copy)
    else
      false -> :ok
      # What is wrong with the copy shows again, and with it what else can be done.
      {:error, reason} -> if Files.busy?(reason), do: {:error, {:busy, reason, copy}}, else: :ok
    end
  end

  defp still?(%Problem{kind: kind}, place) do
    case look(place) do
      {:error, {^kind, _detail}} -> true
      # Damage deep in the file shows only when all of it is read.
      {:ok, _found} -> kind == :damaged and Files.whole(place.database, place) != :ok
      {:error, _other} -> false
    end
  end

  # ── Where everything is ───────────────────────────────────────────────────

  defp place!(repo, opts) do
    if Process.whereis(repo) do
      raise ArgumentError,
            "#{inspect(repo)} is started already. Hob.Storage has to have the database to itself"
    end

    unless repo.__adapter__() == Ecto.Adapters.SQLite3 do
      raise ArgumentError,
            "Hob.Storage is for Ecto.Adapters.SQLite3, and #{inspect(repo)} uses " <>
              inspect(repo.__adapter__())
    end

    config = repo.config()
    database = config[:database]

    if database in [nil, :memory, ":memory:"] do
      raise ArgumentError, "Hob.Storage needs a database in a file, got: #{inspect(database)}"
    end

    # The copy must never be mistaken for the database, nor the other way round.
    own = own_options("the copy")

    options = started_with(repo, own)

    if Keyword.take(options, Keyword.keys(own)) -- own != [] do
      raise ArgumentError,
            "#{inspect(repo)}.init/2 changes the options it is given. Have it return " <>
              "{:ok, Hob.Storage.repo_config(__MODULE__, config)}"
    end

    migrations =
      Keyword.get_lazy(opts, :migrations_path, fn -> Ecto.Migrator.migrations_path(repo) end)

    # Which files count is Ecto's rule, or a migration could wait here for ever unseen.
    files =
      for file <- Path.wildcard(Path.join([literal(migrations), "**", "*.exs"])),
          {version, "_" <> _name} <- [Integer.parse(Path.basename(file))],
          do: {version, file}

    folder = Path.dirname(database)

    %{
      repo: repo,
      database: database,
      folder: folder,
      name: Path.basename(database, Path.extname(database)),
      backups: Path.join(folder, "backups"),
      busy_timeout: Files.busy_timeout(options),
      table: Keyword.get(config, :migration_source, "schema_migrations"),
      files: Enum.sort(files)
    }
  end

  # A folder for `Path.wildcard/1`, which reads `[`, `{` and the `\` of a Windows path as its own signs
  # and then finds nothing: the app would open on a database without tables. `Path.absname/1` writes
  # a Windows path with `/`, and leaves `~` and `..` to the file system.
  defp literal(folder),
    do: folder |> Path.absname() |> String.replace(~r/[\\\[\]{}*?,]/, "\\\\\\0")

  # The options Ecto gives the connections of a repo that is started with `own`.
  defp started_with(repo, own) do
    config = Keyword.merge(repo.config(), own)

    if function_exported?(repo, :init, 2) do
      {:ok, config} = repo.init(:supervisor, config)
      config
    else
      config
    end
  end

  defp newest_known(place),
    do: place.files |> Enum.map(&elem(&1, 0)) |> Enum.max(fn -> 0 end)

  # ── Updating ──────────────────────────────────────────────────────────────

  # Most starts end at the first look, without waiting for anyone's update.
  defp migrate_place(place) do
    case look(place) do
      {:ok, found} -> if up_to_date?(found), do: nothing_to_do(), else: wait_and_update(place)
      error -> error
    end
  end

  defp nothing_to_do, do: {:ok, %{migrated: [], copy: nil}}

  defp wait_and_update(place), do: Files.updating(place, fn -> update(place) end)

  # An empty database is made even if there is no migration: the repo opens two connections, and
  # they would get in each other's way changing a new file to WAL mode.
  defp up_to_date?(found), do: found.pending == [] and not found.new?

  defp update(place) do
    # Another copy of the app may have done it since.
    with {:ok, found} <- look(place),
         false <- up_to_date?(found),
         {:ok, migrations} <- load(found.pending),
         {:ok, result} <-
           Files.making_room(place, fn -> rehearse_and_run(place, found, migrations) end) do
      Files.delete_old_copies(place)
      {:ok, result}
    else
      true -> nothing_to_do()
      error -> error
    end
  end

  defp look(place) do
    with {:ok, applied} <- applied(place), do: compare(place, applied)
  end

  defp compare(place, nil), do: {:ok, %{new?: true, version: 0, pending: place.files}}

  # The app isn't newer than the database if it doesn't know a version above all it knows.
  # Others it may not know either: authors delete old migrations.
  defp compare(place, applied) do
    newest = newest_known(place)

    case Enum.filter(applied, &(&1 > newest)) do
      [] ->
        pending = Enum.reject(place.files, fn {version, _file} -> version in applied end)
        {:ok, %{new?: false, version: Enum.max(applied, fn -> 0 end), pending: pending}}

      newer ->
        {:error,
         {:newer_database, "migrations that this version doesn't have: #{inspect(newer)}"}}
    end
  end

  # The versions of the migrations that have run, or nil for a database with nothing in it.
  defp applied(place) do
    with {:error, reason} <- read_applied(place),
         do: {:error, {Files.why(reason, place, :unreadable), reason}}
  end

  defp read_applied(%{database: database, table: table} = place) do
    case File.stat(database) do
      {:ok, %{access: :read_write}} -> Files.open(database, place, &query_applied(&1, table))
      {:ok, _read_only} -> {:error, :eacces}
      {:error, :enoent} -> {:ok, nil}
      error -> error
    end
  end

  defp query_applied(db, table) do
    case Files.query(db, "SELECT name FROM sqlite_master") do
      {:ok, []} -> {:ok, nil}
      {:ok, tables} -> if [table] in tables, do: query_versions(db, table), else: {:ok, []}
      error -> error
    end
  end

  defp query_versions(db, table) do
    with {:ok, rows} <- Files.query(db, ~s(SELECT version FROM "#{table}")),
         do: {:ok, List.flatten(rows)}
  end

  # Once for both runs: what was rehearsed is what is run.
  defp load(pending) do
    {:ok,
     for {version, file} <- pending do
       modules = file |> Code.compile_file() |> Enum.map(&elem(&1, 0))

       {version,
        Enum.find(modules, &function_exported?(&1, :__migration__, 0)) ||
          raise(Ecto.MigrationError, "#{file} does not define an Ecto.Migration")}
     end}
  catch
    # Everything, here and in `run_here/4`: it is the app's own code, which can raise, throw or exit
    # with anything, and whatever it is, the app has to open and tell the person.
    kind, value -> {:error, {:update_failed, Exception.format(kind, value, __STACKTRACE__)}}
  end

  defp rehearse_and_run(place, found, migrations) do
    count = length(migrations)
    {before, all} = if found.new?, do: {0, count}, else: {count, 2 * count}

    step = fn place, before ->
      Map.put(place, :step, &tell_step(place.on_step, before + &1, all))
    end

    with {:ok, copy} <- rehearse(step.(place, 0), found, migrations),
         {:ok, versions} <- run(step.(place, before), place.database, migrations, "COMMIT"),
         do: {:ok, %{migrated: versions, copy: copy}}
  end

  defp tell_step(nil, _step, _steps), do: :ok
  defp tell_step(on_step, step, steps), do: on_step.(step, steps)

  defp rehearse(_place, %{new?: true}, _migrations), do: {:ok, nil}

  defp rehearse(place, found, migrations),
    do: Files.keep_copy(place, found.version, &run(place, &1, migrations, "ROLLBACK"))

  # Runs the migrations on `database`, all in one transaction that ends with `ending`.
  #
  # In a process of its own: SQLite closes the file when nothing refers to the connection any
  # more, and a repo that can't go on takes the process that started it with it.
  defp run(place, database, migrations, ending) do
    {pid, ref} =
      spawn_monitor(fn -> exit({:ran, run_here(place, database, migrations, ending)}) end)

    ended = receive do: ({:DOWN, ^ref, :process, ^pid, reason} -> reason)

    # If a migration killed that process, the repo ends a little after it.
    repo = Process.monitor(place.repo)
    receive do: ({:DOWN, ^repo, :process, _repo, _reason} -> :ok)

    case ended do
      {:ran, {:ok, versions}} ->
        {:ok, versions}

      {:ran, {:error, error, detail}} ->
        {:error, {Files.why(error, place, :update_failed), detail}}

      reason ->
        {:error, {Files.why(reason, place, :update_failed), Exception.format_exit(reason)}}
    end
  end

  defp run_here(%{repo: repo} = place, database, migrations, ending) do
    {:ok, _apps} = Application.ensure_all_started([:ecto_sql, :ecto_sqlite3])
    options = own_options(database)
    with {:error, error} <- repo |> started_with(options) |> Files.connect(), do: raise(error)
    {:ok, pid} = repo.start_link(options)

    try do
      # Ecto's migrator begins and commits a transaction for each migration, in a process of its
      # own. The sandbox gives all processes one connection and makes those transactions parts of
      # a larger one. It is for tests and only ever rolls back, so begin and end that here.
      owner = Sandbox.start_owner!(repo, shared: true, ownership_timeout: :infinity)
      # Or it would keep the database locked if a migration kills this process.
      Process.link(owner)

      try do
        repo.query!("ROLLBACK", [], log: false)
        repo.query!("BEGIN IMMEDIATE", [], log: false)
        log = if ending == "COMMIT", do: :info, else: false

        count = length(migrations)

        # Once also if there is none: Ecto makes its own table then.
        versions =
          for number <- 1..max(count, 1), reduce: [] do
            versions ->
              if count > 0, do: place.step.(number)
              versions ++ Ecto.Migrator.run(repo, migrations, :up, step: 1, log: log)
          end

        check_references!(repo, place)
        repo.query!(ending, [], log: false)
        repo.query!("BEGIN", [], log: false)
        {:ok, versions}
      after
        Sandbox.stop_owner(owner)
      end
    after
      Supervisor.stop(pid)
    end
  catch
    kind, value ->
      error = Exception.normalize(kind, value, __STACKTRACE__)
      detail = Exception.format(kind, error, __STACKTRACE__)
      {:error, reason_behind(error, repo, database), detail}
  end

  # Another program can have come between `Files.connect/1` and the repo. The pool doesn't say so, and
  # the words of its error don't either, so the database is asked again.
  defp reason_behind(error, repo, database) do
    with true <- no_connection?(error),
         {:error, reason} <- repo |> started_with(own_options(database)) |> Files.connect() do
      reason
    else
      _something_else -> error
    end
  end

  defp no_connection?(%{__struct__: DBConnection.ConnectionError}), do: true
  # As `Sandbox.start_owner!/2` fails.
  defp no_connection?(%MatchError{term: {:error, {error, _stacktrace}}}),
    do: no_connection?(error)

  defp no_connection?(_error), do: false

  defp own_options(database),
    do: [database: database, pool: Sandbox, pool_size: 1, foreign_keys: :off]

  # A database that had such rows before can still be updated: they aren't this update's doing.
  defp check_references!(repo, place) do
    with {:ok, %{rows: [_ | _] = rows}} <- repo.query(@dangling_rows, [], log: false),
         {:ok, before} <- Files.open(place.database, place, &tables_and_dangling_rows/1),
         [_ | _] = worse <- tables_with_more(rows, before) do
      raise Ecto.MigrationError,
            "after the migrations, rows in #{Enum.join(worse, ", ")} belong to rows that don't exist"
    end
  end

  defp tables_and_dangling_rows(db) do
    with {:ok, tables} <- Files.query(db, "SELECT name FROM sqlite_master"),
         {:ok, rows} <- Files.query(db, @dangling_rows),
         do: {:ok, {List.flatten(tables), rows}}
  end

  defp tables_with_more(rows, {old_tables, old_rows}) do
    before = Enum.frequencies_by(old_rows, &hd/1)
    more? = Enum.count(rows) > Enum.count(old_rows)

    # A table with another name than before has its old rows under the new one.
    for {table, count} <- Enum.frequencies_by(rows, &hd/1),
        count > Map.get(before, table, 0),
        table in old_tables or more?,
        do: table
  end

  defp or_problem({:ok, result}, _place), do: {:ok, result}

  defp or_problem({:error, {kind, detail}}, place),
    do: or_problem({:error, {kind, detail, place.database}}, place)

  defp or_problem({:error, {kind, detail, file}}, place) do
    copy = if kind in [:newer_database, :damaged], do: Files.copy_for(place, newest_known(place))

    size =
      case File.stat(place.database) do
        {:ok, %{size: size}} -> size
        {:error, _reason} -> 0
      end

    {:error,
     Problem.new(kind, to_string(detail), %{
       database: place.database,
       file: file,
       backups: place.backups,
       copy: copy,
       room: max(1, ceil(2 * size / 1_000_000))
     })}
  end
end

defmodule Hob.StorageTest do
  # HOB_HOME, the repo and its config and the compiler option below are the whole VM's.
  use ExUnit.Case, async: false
  use ExUnitProperties

  import Hob.TestSupport.Database

  alias Ecto.Adapters.SQL.Sandbox
  alias Exqlite.Sqlite3
  alias Hob.Settings
  alias Hob.Storage
  alias Hob.Storage.Files
  alias Hob.Storage.Problem
  alias Hob.TestSupport.OtherCopy
  alias Hob.TestSupport.OwnSettings
  alias Hob.TestSupport.TestRepo

  # With `:unix` are those that need what Windows hasn't: a folder nobody may write to, a file nobody may
  # read, a limit on a file's size, and a program that goes on with a file that was moved (#162).
  @moduletag :tmp_dir
  @moduletag :capture_log

  defmodule LateRepo do
    # Something happens between hob's own connection and those of the repo.
    use Ecto.Repo, otp_app: :hob, adapter: Ecto.Adapters.SQLite3

    @impl Ecto.Repo
    def init(_type, config) do
      # In the repo's own process, which has its name, and not for the trial on a copy.
      if Process.whereis(__MODULE__) == self() and Path.extname(config[:database]) == ".db",
        do: :persistent_term.get(__MODULE__).()

      quick = [busy_timeout: 100, queue_target: 50, queue_interval: 100]
      {:ok, Hob.Storage.repo_config(__MODULE__, config ++ quick)}
    end
  end

  @root? System.find_executable("id") != nil and match?({"0\n", 0}, System.cmd("id", ["-u"]))

  setup %{tmp_dir: tmp_dir} do
    # A migration that is fixed or run again defines its module again.
    ignore_conflict = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    on_exit(fn ->
      ended()
      Code.put_compiler_option(:ignore_module_conflict, ignore_conflict)
      System.delete_env("HOB_HOME")
      Application.delete_env(:hob, :repo)
      Application.delete_env(:hob, TestRepo)
    end)

    home(tmp_dir)
  end

  # An app's home of its own, and a folder for its migrations.
  defp home(folder) do
    System.put_env("HOB_HOME", folder)
    migrations = Path.join(folder, "migrations")
    database = Storage.database_path(:hob)
    File.mkdir_p!(migrations)
    File.mkdir_p!(Path.dirname(database))
    %{migrations: migrations, database: database}
  end

  defp migration(migrations, version, up, before \\ "") do
    File.write!(Path.join(migrations, "#{version}_step_#{version}.exs"), """
    defmodule Hob.StorageTest.Step#{version} do
      use Ecto.Migration
      #{before}
      def up do
        #{up}
      end
    end
    """)
  end

  defp remove(migrations, version),
    do: File.rm!(Path.join(migrations, "#{version}_step_#{version}.exs"))

  # As the app does when it starts. The copy of the app before it, in this same VM, has ended.
  defp migrate(migrations) do
    ended()
    Storage.migrate(TestRepo, migrations_path: migrations)
  end

  defp ended, do: Files.leave(%{database: TestRepo.config()[:database]})

  defp solve(migrations, problem, choice),
    do: Storage.solve(TestRepo, problem, choice, migrations_path: migrations)

  # So that the tests needn't wait 5 seconds each time.
  defp impatient(_context), do: Application.put_env(:hob, TestRepo, busy_timeout: 200)

  defp backups(database), do: Path.join(Path.dirname(database), "backups")

  defp copies(database) do
    case File.ls(backups(database)) do
      {:ok, files} -> files |> Enum.sort() |> Enum.map(&Path.join(backups(database), &1))
      {:error, :enoent} -> []
    end
  end

  defp replaced(database), do: Enum.filter(copies(database), &(&1 =~ "app-replaced-"))

  # As from a window that has been open for a while.
  defp problem(kind, database) do
    backups = backups(database)
    facts = %{database: database, file: database, backups: backups, copy: nil, room: 1}
    Problem.new(kind, "detail", facts)
  end

  # A made-up copy, as an update of that version would have left it.
  defp backup(database, version, day, content) do
    path = Path.join(backups(database), "app-#{version}-202601#{day}T101112000000.db")
    File.mkdir_p!(backups(database))
    content.(path)
    path
  end

  # Writes over the whole database. The connection of an update before it is closed a little after
  # the update returns, and until then SQLite may have the first page in `app.db-wal` too.
  defp destroy(database) do
    if File.exists?(database <> "-wal") do
      Process.sleep(5)
      destroy(database)
    else
      File.write!(database, String.duplicate("not a database ", 500))
    end
  end

  # Writes over a page in the middle.
  defp damage(path) do
    {:ok, file} = :file.open(path, [:read, :write, :raw, :binary])
    :ok = :file.pwrite(file, 4_096, :binary.copy(<<255>>, 4_096))
    :ok = :file.close(file)
  end

  defp notes(body), do: &sql!(&1, "CREATE TABLE notes AS SELECT '#{body}' AS body")

  describe "the repo's config" do
    test "has the app's database and hob's options, and 2 connections and not Ecto's 10" do
      config = TestRepo.config()
      assert config[:database] == Storage.database_path(:hob)

      assert Keyword.take(config, [:journal_mode, :pool_size]) == [
               journal_mode: :wal,
               pool_size: 2
             ]
    end

    test "what the app says wins, the database above all", %{tmp_dir: tmp_dir} = context do
      own = Path.join(tmp_dir, "own/test.db")
      Application.put_env(:hob, TestRepo, database: own, pool_size: 10, synchronous: :full)
      config = TestRepo.config()
      assert {config[:database], config[:pool_size], config[:synchronous]} == {own, 10, :full}

      migration(context.migrations, 1, "create table(:notes)")
      assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
      assert Map.has_key?(contents(own), "notes")
      refute File.exists?(context.database)
    end

    test "reaches SQLite" do
      start_supervised!(TestRepo)

      for {pragma, value} <- [journal_mode: "wal", foreign_keys: 1, synchronous: 1] do
        assert {pragma, [[value]]} == {pragma, TestRepo.query!("PRAGMA #{pragma}").rows}
      end
    end

    test "lets a transaction that reads first wait for another writer, and others read on",
         context do
      {:ok, _} = migrate(context.migrations)
      start_supervised!(TestRepo)
      TestRepo.query!("CREATE TABLE t (x)")
      {:ok, other} = Sqlite3.open(context.database)
      :ok = Sqlite3.execute(other, "BEGIN IMMEDIATE; INSERT INTO t VALUES (1)")
      test = self()

      transaction =
        Task.async(fn ->
          send(test, :started)

          TestRepo.transaction(fn ->
            [[count]] = TestRepo.query!("SELECT count(*) FROM t").rows
            TestRepo.query!("INSERT INTO t VALUES (2)")
            count
          end)
        end)

      assert_receive :started
      assert Task.yield(transaction, 100) == nil
      assert TestRepo.query!("SELECT count(*) FROM t").rows == [[0]]
      assert Task.yield(transaction, 0) == nil
      :ok = Sqlite3.execute(other, "COMMIT")
      :ok = Sqlite3.close(other)
      assert Task.await(transaction) == {:ok, 1}
    end

    test "can have Ecto's sandbox for the tests of an app that migrates when it starts",
         context do
      Application.put_env(:hob, TestRepo, pool: Sandbox)
      migration(context.migrations, 1, "create table(:notes)")

      assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
      start_supervised!(TestRepo)
      Sandbox.mode(TestRepo, :manual)

      for _test <- 1..2 do
        owner = Sandbox.start_owner!(TestRepo, shared: true)
        assert TestRepo.query!("SELECT * FROM notes").rows == []
        TestRepo.query!("INSERT INTO notes DEFAULT VALUES")
        Sandbox.stop_owner(owner)
      end
    end
  end

  defmodule Stubborn do
    use Ecto.Repo, otp_app: :hob, adapter: Ecto.Adapters.SQLite3
    def init(_type, config), do: {:ok, Keyword.put(config, :database, "always this one")}
  end

  test "a repo that can't be given a copy, or is started, or has no file, is an error", context do
    Application.put_env(:hob, Stubborn, [])

    assert_raise ArgumentError, ~r/init\/2 changes the options/, fn ->
      Storage.migrate(Stubborn)
    end

    Application.put_env(:hob, TestRepo, database: ":memory:")
    assert_raise ArgumentError, ~r/in a file/, fn -> migrate(context.migrations) end

    Application.delete_env(:hob, TestRepo)
    start_supervised!(TestRepo)
    assert_raise ArgumentError, ~r/started already/, fn -> migrate(context.migrations) end
  end

  describe "migrate/2" do
    test "makes a new database without copying anything", context do
      File.rm_rf!(Path.dirname(context.database))
      migration(context.migrations, 1, "create table(:notes)")

      assert migrate(context.migrations) == {:ok, %{migrated: [1], copy: nil}}
      assert Map.has_key?(contents(context.database), "notes")
      assert copies(context.database) == []
    end

    test "makes the database also for an app without migrations, and doesn't copy it later",
         context do
      assert migrate(context.migrations) == {:ok, %{migrated: [], copy: nil}}
      assert sql!(context.database, "PRAGMA journal_mode") == [["wal"]]

      File.write!(context.database, "")
      migration(context.migrations, 1, "create table(:notes)")
      assert migrate(context.migrations) == {:ok, %{migrated: [1], copy: nil}}
    end

    test "copies the database as it was, once, and leaves an up-to-date one alone", context do
      migration(context.migrations, 1, "create table(:notes)")
      {:ok, _} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO notes (id) VALUES (7)")
      before = contents(context.database)
      migration(context.migrations, 2, ~s|execute "DROP TABLE notes"|)

      assert {:ok, %{migrated: [2], copy: copy}} = migrate(context.migrations)
      assert contents(copy) == before
      refute Map.has_key?(contents(context.database), "notes")

      assert migrate(context.migrations) == {:ok, %{migrated: [], copy: nil}}
      assert copies(context.database) == [copy]
    end

    test "sees the migrations Ecto sees: in folders below, and in the repo's own table",
         context do
      Application.put_env(:hob, TestRepo, migration_source: "my versions")
      File.mkdir_p!(Path.join(context.migrations, "2026"))
      migration(Path.join(context.migrations, "2026"), 1, "create table(:notes)")
      File.write!(Path.join(context.migrations, "notes.exs"), "raise \"not a migration\"")

      assert migrate(context.migrations) == {:ok, %{migrated: [1], copy: nil}}
      assert migrate(context.migrations) == {:ok, %{migrated: [], copy: nil}}
      assert sql!(context.database, ~s(SELECT version FROM "my versions")) == [[1]]
    end

    test "accepts a database whose old migrations the app no longer has", context do
      migration(context.migrations, 1, "create table(:notes)")
      migration(context.migrations, 2, "create table(:tags)")
      {:ok, _} = migrate(context.migrations)
      remove(context.migrations, 1)

      assert migrate(context.migrations) == {:ok, %{migrated: [], copy: nil}}
    end

    test "tells each step before it is done, those on the copy too", context do
      test = self()
      on_step = &send(test, {:step, &1, &2})

      told = fn ->
        for _ <- 1..10, do: receive(do: ({:step, _, _} = step -> step), after: (0 -> nil))
      end

      run = fn ->
        ended()
        Storage.migrate(TestRepo, migrations_path: context.migrations, on_step: on_step)
      end

      migration(context.migrations, 1, "send(:persistent_term.get(:hob_steps), :first)")
      :persistent_term.put(:hob_steps, test)
      on_exit(fn -> :persistent_term.erase(:hob_steps) end)
      migration(context.migrations, 2, ":ok")
      assert {:ok, %{migrated: [1, 2]}} = run.()
      assert {:messages, [{:step, 1, 2}, :first, {:step, 2, 2}]} = Process.info(test, :messages)
      assert Enum.reject(told.(), &is_nil/1) == [{:step, 1, 2}, {:step, 2, 2}]

      migration(context.migrations, 3, ":ok")
      assert {:ok, %{migrated: [3]}} = run.()
      assert Enum.reject(told.(), &is_nil/1) == [{:step, 1, 2}, {:step, 2, 2}]
      assert {:ok, %{migrated: []}} = run.()
      assert Enum.reject(told.(), &is_nil/1) == []
    end

    test "keeps hob's own table apart from the app's migrations", context do
      OwnSettings.stop_hobs()
      # A first version of the app without migrations, which has saved a setting.
      {:ok, _} = migrate(context.migrations)
      Application.put_env(:hob, :repo, TestRepo)
      start_supervised!(TestRepo)
      start_supervised!(Settings)
      :ok = Settings.put(:theme, "dark")
      :ok = Settings.flush()
      stop_supervised!(TestRepo)
      migration(context.migrations, 1, "create table(:notes)")

      assert {:ok, %{migrated: [1], copy: copy}} = migrate(context.migrations)
      assert sql!(context.database, "SELECT version FROM schema_migrations") == [[1]]
      assert Enum.sort(Map.keys(contents(copy))) == ["hob_settings", "schema_migrations"]
      stop_supervised!(Settings)
      start_supervised!(TestRepo)
      start_supervised!(Settings)
      assert Settings.get(:theme) == "dark"
    end

    test "lets a migration use the repo by name, and transactions of its own", context do
      sql!(context.database, "CREATE TABLE notes (body)")

      migration(context.migrations, 1, """
      Hob.TestSupport.TestRepo.query!("INSERT INTO notes VALUES (1)")
      repo().transaction(fn -> repo().query!("INSERT INTO notes VALUES (2)") end)
      """)

      assert {:ok, %{migrated: [1], copy: copy}} = migrate(context.migrations)
      assert sql!(context.database, "SELECT body FROM notes") == [[1], [2]]
      assert sql!(copy, "SELECT body FROM notes") == []
    end

    test "keeps the rows that belong to a table that is rebuilt", context do
      migration(context.migrations, 1, """
      create table(:lists) do
        add :name, :text
      end
      create table(:items) do
        add :list_id, references(:lists, on_delete: :delete_all)
      end
      """)

      {:ok, _} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO lists VALUES (1, 'a')")
      sql!(context.database, "INSERT INTO items VALUES (1, 1), (2, 1)")

      migration(context.migrations, 2, """
      create table(:new_lists) do
        add :name, :text, null: false
      end
      execute "INSERT INTO new_lists SELECT * FROM lists"
      drop table(:lists)
      rename table(:new_lists), to: table(:lists)
      """)

      assert {:ok, %{migrated: [2]}} = migrate(context.migrations)
      assert sql!(context.database, "SELECT id, list_id FROM items") == [[1, 1], [2, 1]]

      # What foreign keys are for is still seen to, at the end.
      before = contents(context.database)
      migration(context.migrations, 3, ~s|execute "DELETE FROM lists"|)

      assert {:error, %Problem{kind: :update_failed, detail: detail}} =
               migrate(context.migrations)

      assert detail =~ "rows in items belong to rows that don't exist"
      assert contents(context.database) == before

      # Also if there was such a row before.
      sql!(context.database, "INSERT INTO items VALUES (3, 99)")
      assert {:error, %Problem{kind: :update_failed}} = migrate(context.migrations)
      assert sql!(context.database, "SELECT count(*) FROM lists") == [[1]]

      # That row isn't held against an update that has nothing to do with it.
      migration(context.migrations, 3, "rename table(:items), to: table(:things)")
      assert {:ok, %{migrated: [3]}} = migrate(context.migrations)
    end

    test "copies a database with rows that break a rule of their table", context do
      sql!(context.database, "CREATE TABLE tags (name)")
      sql!(context.database, "INSERT INTO tags VALUES (NULL)")
      {:ok, db} = Sqlite3.open(context.database)

      :ok =
        Sqlite3.execute(db, """
        PRAGMA writable_schema = ON;
        UPDATE sqlite_master SET sql = 'CREATE TABLE tags (name NOT NULL)' WHERE name = 'tags';
        """)

      :ok = Sqlite3.close(db)
      assert sql!(context.database, "PRAGMA quick_check") == [["NULL value in tags.name"]]
      migration(context.migrations, 1, "create table(:notes)")
      assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
    end
  end

  test "copies are kept of the last 3 versions only, and nothing else is deleted", context do
    migration(context.migrations, 1, "create table(:notes)")
    {:ok, _} = migrate(context.migrations)
    first = backup(context.database, 1, "01", &File.write!(&1, ""))

    [mine, other_database, replaced, killed, killed_journal] =
      for file <- [
            "app-mine.db",
            "app-2-1-20260101T000000000000.db",
            "app-replaced-20260101T000000000000.db",
            "app-1-20260101T000000000000.db.tmp",
            "app-1-20260101T000000000000.db.tmp-journal"
          ] do
        path = Path.join(backups(context.database), file)
        File.write!(path, "")
        path
      end

    made =
      for version <- 2..6 do
        migration(context.migrations, version, """
        # What a killed copy of the app has left is gone before it is needed as room.
        false = File.exists?(#{inspect(killed)})
        create table(:notes_#{version})
        """)

        assert {:ok, %{copy: copy}} = migrate(context.migrations)
        assert Path.basename(copy) =~ ~r/^app-#{version - 1}-/
        # Of the same version, the older one goes.
        refute File.exists?(first)
        copy
      end

    assert copies(context.database) ==
             Enum.sort([mine, other_database, replaced | Enum.take(made, -3)])

    refute File.exists?(killed)
    refute File.exists?(killed_journal)
  end

  describe "a folder" do
    test "with spaces and letters that aren't English works, a choice too", %{tmp_dir: tmp_dir} do
      context = home(Path.join(tmp_dir, "Jörg Müller's Dateien 日本"))
      migration(context.migrations, 1, "create table(:notes)")
      assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
      migration(context.migrations, 2, "create table(:tags)")
      assert {:ok, %{migrated: [2], copy: copy}} = migrate(context.migrations)
      before = contents(copy)
      destroy(context.database)
      assert {:error, %Problem{kind: :damaged} = problem} = migrate(context.migrations)
      assert {:ok, %{migrated: [2]}} = solve(context.migrations, problem, :restore)
      assert contents(context.database)["notes"] == before["notes"]
    end

    test "with the signs of a wildcard in its name hides no migration", %{tmp_dir: tmp_dir} do
      context = home(Path.join(tmp_dir, "Notes [beta] {1,2}"))
      migration(context.migrations, 1, "create table(:notes)")
      assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
      assert Map.has_key?(contents(context.database), "notes")
    end

    if match?({:win32, _}, :os.type()) do
      test "written with backslashes hides no migration", context do
        migration(context.migrations, 1, "create table(:notes)")
        folder = String.replace(context.migrations, "/", "\\")
        assert {:ok, %{migrated: [1]}} = migrate(folder)
        assert Map.has_key?(contents(context.database), "notes")
      end
    end

    # The name of a copy is longer than that of the database and of the lock file.
    test "where only the path of a copy is too long is no fault of the update", context do
      longest = if match?({:win32, _}, :os.type()), do: 260, else: 512
      folder = Path.dirname(context.database)
      missing = longest - 32 - String.length(folder)
      parts = for _ <- 1..div(missing, 60)//1, do: String.duplicate("x", 59)
      rest = String.duplicate("y", rem(missing, 60))
      context = home(Path.join([context.tmp_dir | parts] ++ [rest]))

      migration(context.migrations, 1, "create table(:notes)")
      assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
      before = contents(context.database)
      migration(context.migrations, 2, "create table(:tags)")
      assert {:error, %Problem{kind: :unreadable} = problem} = migrate(context.migrations)
      assert problem.detail =~ "unable to open database"
      assert contents(context.database) == before
    end
  end

  describe "a failed update" do
    setup context do
      migration(context.migrations, 1, "create table(:notes)")
      {:ok, _} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO notes VALUES (1)")
      %{before: contents(context.database)}
    end

    test "leaves nothing of the migrations before the one that fails, so the older app opens",
         context do
      migration(context.migrations, 2, ~s|execute "DELETE FROM notes"|)
      # Ecto would leave what this one does in any case.
      migration(context.migrations, 3, "create table(:half)", "@disable_ddl_transaction true")
      migration(context.migrations, 4, ~s|raise "boom"|)

      for _start <- 1..2 do
        assert {:error, %Problem{} = problem} = migrate(context.migrations)
        assert {problem.kind, problem.copy} == {:update_failed, nil}
        assert Keyword.keys(problem.choices) == [:retry]
        assert problem.detail =~ "boom"
        assert problem.detail =~ "4_step_4.exs"
        assert contents(context.database) == context.before
        assert copies(context.database) == []
      end

      for version <- 2..4, do: remove(context.migrations, version)
      assert migrate(context.migrations) == {:ok, %{migrated: [], copy: nil}}
    end

    test "is solved by trying again when the app is fixed", context do
      migration(context.migrations, 2, "this is not Elixir)")
      assert {:error, %Problem{kind: :update_failed} = problem} = migrate(context.migrations)
      assert problem.detail =~ "2_step_2.exs"
      assert {:error, %Problem{} = problem} = solve(context.migrations, problem, :retry)

      migration(context.migrations, 2, "create table(:tags)")
      assert {:ok, %{migrated: [2]}} = solve(context.migrations, problem, :retry)
    end

    test "leaves nothing either if it only fails after the rehearsal", context do
      migration(context.migrations, 2, ~s|execute "DELETE FROM notes"|)
      rehearsed = Path.join(context.tmp_dir, "rehearsed")

      migration(context.migrations, 3, """
      if File.exists?(#{inspect(rehearsed)}), do: raise("boom"), else: File.write!(#{inspect(rehearsed)}, "")
      """)

      assert {:error, %Problem{kind: :update_failed}} = migrate(context.migrations)
      assert contents(context.database) == context.before
      # This time the database was touched, so there is a copy.
      assert [copy] = copies(context.database)
      assert contents(copy) == context.before
    end

    test "for want of room is told as that, and first gives up older copies", context do
      # SQLite reports a database at its largest size just as it does a full disk.
      Application.put_env(:hob, TestRepo, custom_pragmas: [max_page_count: 20])
      migration(context.migrations, 2, "create table(:tags)")

      migration(context.migrations, 3, """
      execute "CREATE TABLE big AS SELECT randomblob(500000) AS body"
      """)

      for {version, day} <- [{0, "01"}, {1, "02"}, {1, "03"}],
          do: backup(context.database, version, day, notes("old"))

      assert {:error, %Problem{kind: :disk_full} = problem} = migrate(context.migrations)
      assert problem.text =~ "at least 1 MB"
      assert problem.detail =~ "database or disk is full"
      assert contents(context.database) == context.before
      assert [last] = copies(context.database)
      assert last =~ "app-1-20260103"
    end

    test "for want of room only after the rehearsal comes to an end too", context do
      Application.put_env(:hob, TestRepo, custom_pragmas: [max_page_count: 20])

      migration(context.migrations, 2, """
      [[_, _, path] | _] = repo().query!("PRAGMA database_list").rows
      unless path =~ "backups", do: execute "CREATE TABLE big AS SELECT randomblob(500000) AS body"
      """)

      for day <- ["01", "02", "03"], do: backup(context.database, 1, day, notes("old"))
      assert {:error, %Problem{kind: :disk_full}} = migrate(context.migrations)
      assert contents(context.database) == context.before
      assert [last] = copies(context.database)
      assert last =~ "app-1-20260103"
    end

    @tag :unix
    test "for want of room for the copy leaves no half a copy", context do
      sql!(
        context.database,
        "INSERT INTO notes WITH RECURSIVE n(x) AS (SELECT 2 UNION ALL SELECT x + 1 FROM n WHERE x < 300000) SELECT x FROM n"
      )

      before = contents(context.database)
      migration(context.migrations, 2, ~s|execute "DELETE FROM notes"|)

      # No file of this process can grow over 460,800 bytes, or twice that: some shells count
      # blocks of 1024 bytes. Both are less than what hob tries to write when it asks for room.
      app = OtherCopy.start(:migrate, [context.migrations], shell: "trap '' XFSZ; ulimit -f 900")

      assert {:error, %Problem{kind: :disk_full}} = OtherCopy.next(app)
      assert contents(context.database) == before
      assert copies(context.database) == []
    end

    @tag skip: @root? and "root can write anywhere"
    @tag :unix
    test "in a folder that can't be written to names the folder", context do
      folder = Path.dirname(context.database)
      on_exit(fn -> File.chmod!(folder, 0o755) end)

      # Also when there is nothing to update: the app couldn't save anything.
      for step <- [
            fn -> :up_to_date end,
            fn -> migration(context.migrations, 2, "create table(:tags)") end
          ] do
        step.()
        File.chmod!(folder, 0o555)
        assert {:error, %Problem{kind: :not_writable} = problem} = migrate(context.migrations)
        assert problem.text =~ folder
        File.chmod!(folder, 0o755)
        File.chmod!(context.database, 0o444)
        assert {:error, %Problem{kind: :not_writable}} = migrate(context.migrations)
        File.chmod!(context.database, 0o644)
      end

      assert contents(context.database) == context.before
      assert {:ok, %{migrated: [2]}} = migrate(context.migrations)

      System.put_env("HOB_HOME", Path.join(folder, "deeper"))
      File.chmod!(folder, 0o555)
      assert {:error, %Problem{kind: :not_writable}} = migrate(context.migrations)
    end

    @tag skip: @root? and "root can write anywhere"
    test "with a lock file that can't be written to stops there, and names it", context do
      lock = context.database <> ".migrate.lock"
      migration(context.migrations, 2, "create table(:tags)")
      File.chmod!(lock, 0o444)

      # SQLite would open it to read only, and then a lock on it keeps nobody out.
      assert {:error, %Problem{kind: :not_writable} = problem} = migrate(context.migrations)
      assert problem.file == lock
      assert problem.text =~ lock
      assert problem.detail =~ lock
      assert Keyword.keys(problem.choices) == [:retry]
      assert contents(context.database) == context.before

      File.chmod!(lock, 0o644)
      assert {:ok, %{migrated: [2]}} = solve(context.migrations, problem, :retry)
    end

    test "with a damaged lock file names that, and doesn't call the data damaged", context do
      lock = context.database <> ".migrate.lock"
      ended()
      File.write!(lock, String.duplicate("not a database ", 500))

      # Also in the way of a choice.
      for go <- [&migrate/1, &solve(&1, problem(:damaged, context.database), :start_empty)] do
        assert {:error, %Problem{kind: :unreadable} = problem} = go.(context.migrations)
        assert problem.file == lock
        assert problem.text =~ lock
        assert problem.text =~ "Your data isn't in it"
        assert problem.detail =~ lock
        assert Keyword.keys(problem.choices) == [:retry]
      end

      assert contents(context.database) == context.before
      File.rm!(lock)
      assert {:ok, _} = migrate(context.migrations)
    end

    test "because another copy of the app is updating says so after a while", context do
      migration(context.migrations, 2, "create table(:tags)")
      {:ok, other} = Sqlite3.open(context.database <> ".migrate.lock")
      :ok = Sqlite3.execute(other, "BEGIN IMMEDIATE")

      assert {:error, %Problem{kind: :busy} = problem} = migrate(context.migrations)
      assert contents(context.database) == context.before
      :ok = Sqlite3.close(other)
      assert {:ok, %{migrated: [2]}} = solve(context.migrations, problem, :retry)
    end
  end

  describe "a database from a newer version" do
    setup context do
      migration(context.migrations, 1, "create table(:notes)")
      {:ok, _} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO notes VALUES (1)")
      old = contents(context.database)

      migration(context.migrations, 3, "create table(:tags)")
      migration(context.migrations, 4, "create table(:links)")
      {:ok, %{copy: copy}} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO notes VALUES (2)")

      # The older app, which has a migration of its own too.
      for version <- [3, 4], do: remove(context.migrations, version)
      migration(context.migrations, 2, "create table(:other)")
      %{old: old, new: contents(context.database), copy: copy}
    end

    test "is left alone, and the copy from before is offered", context do
      assert {:error, %Problem{kind: :newer_database} = problem} = migrate(context.migrations)
      assert problem.detail =~ "[3, 4]"
      assert %{path: path, version: 1, made_at: %DateTime{}} = problem.copy
      assert path == context.copy
      assert [restore: "Open the copy from " <> _] = problem.choices
      assert contents(context.database) == context.new

      assert {:ok, %{migrated: [2]}} = solve(context.migrations, problem, :restore)
      now = contents(context.database)
      assert now["notes"] == context.old["notes"]
      assert Map.has_key?(now, "other")

      # What was replaced is kept, and so is the copy, or rather a newer one of the same.
      assert [copy] = copies(context.database) -- replaced(context.database)
      assert contents(copy) == context.old
      assert [replaced] = replaced(context.database)
      assert contents(replaced) == context.new
    end

    test "can be put aside when there is no copy this version can open", context do
      File.rename!(context.copy, String.replace(context.copy, "app-1-", "app-9-"))
      assert {:error, %Problem{kind: :newer_database} = problem} = migrate(context.migrations)
      assert {problem.copy, Keyword.keys(problem.choices)} == {nil, [:start_empty]}

      assert {:ok, %{migrated: [1, 2]}} = solve(context.migrations, problem, :start_empty)
      assert {_, []} = contents(context.database)["notes"]
      assert [replaced] = replaced(context.database)
      assert contents(replaced) == context.new
    end

    test "isn't replaced while another copy of the app has it open", context do
      {:error, problem} = migrate(context.migrations)
      {:ok, other} = Sqlite3.open(context.database)
      :ok = Sqlite3.execute(other, "INSERT INTO notes VALUES (3)")

      assert {:error, %Problem{kind: :busy}} = solve(context.migrations, problem, :restore)
      :ok = Sqlite3.close(other)
      assert sql!(context.database, "SELECT id FROM notes") == [[1], [2], [3]]
      assert copies(context.database) == [context.copy]

      assert File.ls!(Path.dirname(context.database)) --
               ["app.db", "app.db.migrate.lock", "backups"] == []
    end
  end

  describe "a damaged database" do
    setup context do
      migration(context.migrations, 1, "create table(:notes)")
      File.write!(context.database, String.duplicate("not a database ", 500))
      :ok
    end

    test "is left alone, and the newest copy that isn't damaged too is offered", context do
      backup(context.database, 0, "01", notes("oldest"))
      good = backup(context.database, 0, "02", notes("newest"))
      backup(context.database, 0, "03", &File.write!(&1, "not a database either"))

      # One that opens, with a page in the middle overwritten.
      backup(context.database, 0, "04", fn path ->
        sql!(path, "CREATE TABLE notes AS SELECT hex(randomblob(40000)) AS body")
        damage(path)
      end)

      assert {:error, %Problem{kind: :damaged} = problem} = migrate(context.migrations)
      assert problem.text =~ context.database
      assert problem.copy.path == good
      assert problem.copy.made_at == ~U[2026-01-02 10:11:12Z]
      assert File.read!(context.database) =~ ~r/^(not a database )+$/

      # That copy has a table that migration 1 makes, too.
      migration(context.migrations, 1, "create table(:tags)")
      assert {:ok, %{migrated: [1]}} = solve(context.migrations, problem, :restore)
      assert sql!(context.database, "SELECT body FROM notes") == [["newest"]]
      assert [replaced] = replaced(context.database)
      assert File.read!(replaced) =~ "not a database"
    end

    for choice <- [:start_empty, :restore] do
      # Windows doesn't move a file that is open: "waits for a program that has the database open" below.
      @tag :unix
      test "is put aside with all that belongs to it: #{choice}", context do
        # Another copy of the app has the database open, and saved a row that SQLite still has in
        # `app.db-wal` only. Then something writes over the database.
        File.rm!(context.database)
        sql!(context.database, "PRAGMA journal_mode = WAL")
        sql!(context.database, "CREATE TABLE notes (body)")
        {:ok, other} = Sqlite3.open(context.database)
        :ok = Sqlite3.execute(other, "INSERT INTO notes VALUES ('saved')")
        File.write!(context.database, String.duplicate("not a database ", 1_000))
        wal = File.read!(context.database <> "-wal")
        assert wal =~ "saved"

        if unquote(choice) == :restore, do: backup(context.database, 0, "02", notes("copy"))
        migration(context.migrations, 1, "create table(:tags)")
        assert {:error, %Problem{kind: :damaged} = problem} = migrate(context.migrations)
        assert Keyword.keys(problem.choices) == [unquote(choice), :retry]
        assert {:ok, %{migrated: [1]}} = solve(context.migrations, problem, unquote(choice))
        :ok = Sqlite3.close(other)

        now = contents(context.database)
        assert Map.has_key?(now, "tags")
        if unquote(choice) == :restore, do: assert({_, [["copy"]]} = now["notes"])
        assert [replaced, _shm, replaced_wal] = replaced(context.database)
        assert replaced_wal == replaced <> "-wal"
        assert File.read!(replaced_wal) == wal
      end
    end
  end

  describe "replacing the database" do
    setup context do
      migration(context.migrations, 1, "create table(:notes)")
      {:ok, _} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO notes VALUES (1)")
      migration(context.migrations, 2, "create table(:tags)")
      {:ok, _} = migrate(context.migrations)
      newer = Path.join(context.tmp_dir, "newer")
      File.cp_r!(context.migrations, newer)
      remove(context.migrations, 2)
      %{newer: newer}
    end

    test "isn't done by a second window whose problem has solved itself: newer", context do
      # Two copies of the older version, each with its window.
      {:error, %Problem{kind: :newer_database} = one} = migrate(context.migrations)
      {:error, other} = migrate(context.migrations)

      assert {:ok, _} = solve(context.migrations, one, :restore)
      ended()
      sql!(context.database, "INSERT INTO notes VALUES (2)")

      assert {:ok, %{migrated: []}} = solve(context.migrations, other, :restore)
      assert sql!(context.database, "SELECT id FROM notes") == [[1], [2]]
      assert [_only_one] = replaced(context.database)
    end

    for choice <- [:restore, :start_empty] do
      test "isn't done by a second window whose problem has solved itself: damaged, #{choice}",
           context do
        destroy(context.database)
        if unquote(choice) == :start_empty, do: File.rm_rf!(backups(context.database))
        {:error, %Problem{kind: :damaged} = one} = migrate(context.migrations)
        {:error, other} = migrate(context.migrations)

        assert {:ok, _} = solve(context.migrations, one, unquote(choice))
        ended()
        sql!(context.database, "INSERT INTO notes VALUES (2)")

        assert {:ok, %{migrated: []}} = solve(context.migrations, other, unquote(choice))
        assert [2] in sql!(context.database, "SELECT id FROM notes")
        assert [_only_one] = replaced(context.database)
      end
    end

    test "is still done for damage deep in the file, where only an update finds it", context do
      File.rm_rf!(backups(context.database))
      File.rm!(context.database)
      sql!(context.database, "CREATE TABLE notes AS SELECT hex(randomblob(40000)) AS body")
      damage(context.database)
      migration(context.migrations, 1, "create table(:tags)")

      assert {:error, %Problem{kind: :damaged} = problem} = migrate(context.migrations)
      assert {:ok, %{migrated: [1]}} = solve(context.migrations, problem, :start_empty)
    end

    test "offers another copy if the one chosen is gone", context do
      {:error, problem} = migrate(context.migrations)
      File.rm!(problem.copy.path)
      older = backup(context.database, 0, "01", notes("older"))

      assert {:error, %Problem{kind: :newer_database} = problem} =
               solve(context.migrations, problem, :restore)

      assert problem.copy.path == older
      assert replaced(context.database) == []
    end

    test "waits until no other copy of the app uses the database, also before its repo is started",
         context do
      {:error, problem} = migrate(context.migrations)
      app = OtherCopy.start(:migrate_and_wait, [context.newer])
      assert {:ok, %{migrated: []}} = OtherCopy.next(app)
      before = contents(context.database)

      assert {:error, %Problem{kind: :busy}} = solve(context.migrations, problem, :restore)
      assert contents(context.database) == before
      assert replaced(context.database) == []

      OtherCopy.kill(app)
      assert {:ok, _} = solve(context.migrations, problem, :restore)
    end

    test "makes a start wait until it is done", context do
      ended()
      {:ok, other} = Sqlite3.open(context.database <> ".migrate.lock")
      :ok = Sqlite3.execute(other, "BEGIN EXCLUSIVE")
      start = Task.async(fn -> migrate(context.newer) end)
      assert Task.yield(start, 300) == nil
      :ok = Sqlite3.close(other)
      assert Task.await(start) == {:ok, %{migrated: [], copy: nil}}
    end

    @tag skip: @root? and "root can write anywhere"
    test "isn't done with a lock file that can't be written to", context do
      {:error, problem} = migrate(context.migrations)
      app = OtherCopy.start(:migrate_and_wait, [context.newer])
      assert {:ok, %{migrated: []}} = OtherCopy.next(app)
      before = contents(context.database)
      File.chmod!(context.database <> ".migrate.lock", 0o444)

      assert {:error, %Problem{kind: :not_writable}} =
               solve(context.migrations, problem, :restore)

      assert contents(context.database) == before
      assert replaced(context.database) == []
      OtherCopy.kill(app)
    end

    test "that a kill has cut short is finished by the next start, or never happened", context do
      new = context.database <> ".new"
      {:ok, _} = migrate(context.newer)

      # Before the old one is moved away.
      notes("copy").(new)
      for part <- [".tmp", ".tmp-journal"], do: File.write!(new <> part, "half a copy")
      before = contents(context.database)
      assert {:ok, _} = migrate(context.newer)
      assert contents(context.database) == before
      assert Path.wildcard(new <> "*") == []

      # After that.
      notes("copy").(new)
      File.rename!(context.database, Path.join(backups(context.database), "app-replaced-1.db"))
      # What SQLite had not written into the old one yet would damage the new one.
      File.write!(context.database <> "-wal", "rows of the old one")
      remove(context.newer, 1)
      assert {:ok, %{migrated: [2]}} = migrate(context.newer)
      assert sql!(context.database, "SELECT body FROM notes") == [["copy"]]
      refute File.exists?(new)
      assert [wal] = Enum.filter(replaced(context.database), &(&1 =~ "-wal"))
      assert File.read!(wal) == "rows of the old one"
    end

    for choice <- [:restore, :start_empty] do
      @tag :windows
      test "waits for a program that has the database open, and then says so: #{choice}",
           context do
        if unquote(choice) == :start_empty, do: File.rm_rf!(backups(context.database))
        {:error, %Problem{kind: :newer_database} = problem} = migrate(context.migrations)
        assert Keyword.keys(problem.choices) == [unquote(choice)]
        sql!(context.database, "PRAGMA journal_mode = DELETE")
        before = contents(context.database)
        {:ok, other} = Sqlite3.open(context.database)
        :ok = Sqlite3.execute(other, "INSERT INTO notes VALUES (2)")

        assert {:error, %Problem{kind: :busy} = busy} =
                 solve(context.migrations, problem, unquote(choice))

        assert busy.text =~ "Close the other one and try again"
        assert replaced(context.database) == []
        refute File.exists?(context.database <> ".new")
        {definition, [[1]]} = before["notes"]
        assert contents(context.database) == %{before | "notes" => {definition, [[1], [2]]}}

        # As a virus scanner, which lets go after a moment.
        closing =
          Task.async(fn ->
            Process.sleep(500)
            Sqlite3.close(other)
          end)

        assert {:ok, _} = solve(context.migrations, problem, unquote(choice))
        assert Task.await(closing) == :ok
        assert [replaced] = replaced(context.database)
        assert sql!(replaced, "SELECT id FROM notes") == [[1], [2]]
      end
    end

    # On Windows the file can't be moved then. The test before this one is for that.
    @tag :unix
    test "loses nothing of a program that isn't hob and has the database open", context do
      {:error, problem} = migrate(context.migrations)
      # In this mode SQLite can't tell that anyone has it open.
      sql!(context.database, "PRAGMA journal_mode = DELETE")
      {:ok, other} = Sqlite3.open(context.database)
      :ok = Sqlite3.execute(other, "INSERT INTO notes VALUES (2)")
      %{inode: file} = File.stat!(context.database)
      assert {:ok, _} = solve(context.migrations, problem, :restore)

      # The file it has open is the one that is kept, not a copy of it.
      assert [replaced] = replaced(context.database)
      assert File.stat!(replaced).inode == file

      # It is told, instead of writing to a file nobody reads.
      assert {:error, reason} = Sqlite3.execute(other, "INSERT INTO notes VALUES (3)")
      assert reason =~ "readonly"
      :ok = Sqlite3.close(other)
      assert sql!(replaced, "SELECT id FROM notes") == [[1], [2]]
      assert sql!(context.database, "SELECT id FROM notes") == [[1]]
    end

    @tag skip: @root? and "root can read anything"
    @tag :unix
    test "isn't offered for a file that only can't be read now", context do
      {:ok, other} = Sqlite3.open(context.database)
      :ok = Sqlite3.execute(other, "INSERT INTO notes VALUES (2)")
      shm = context.database <> "-shm"
      File.chmod!(shm, 0o000)
      # Locks are the whole VM's, so it takes another one to see it as a stranger does.
      app = OtherCopy.start(:migrate, [context.newer])
      assert {:error, %Problem{kind: :unreadable} = problem} = OtherCopy.next(app)
      assert Keyword.keys(problem.choices) == [:retry]
      assert problem.text =~ context.database

      File.chmod!(shm, 0o644)
      assert {:ok, _} = solve(context.newer, problem, :retry)
      :ok = Sqlite3.close(other)
    end
  end

  describe "a database another program has locked" do
    # IMMEDIATE lets others read, EXCLUSIVE doesn't, but in WAL mode both do. The first time the app
    # updates a file that isn't in that mode, it has to change it, and SQLite refuses that at once.
    setup :impatient

    for lock <- ["IMMEDIATE", "EXCLUSIVE"], mode <- ["DELETE", "WAL"] do
      test "is busy if there is something to migrate, until it is let go: #{lock}, #{mode}",
           context do
        migration(context.migrations, 1, "create table(:notes)")
        {:ok, _} = migrate(context.migrations)
        sql!(context.database, "INSERT INTO notes VALUES (1)")
        before = contents(context.database)
        migration(context.migrations, 2, "create table(:tags)")
        other = lock(context.database, unquote(mode), unquote(lock))

        assert {:error, %Problem{kind: :busy} = problem} = migrate(context.migrations)
        assert Keyword.keys(problem.choices) == [:retry]
        assert problem.detail =~ ~r/database is locked|Database busy/
        # And again for a person who tries too early.
        assert {:error, %Problem{kind: :busy}} = solve(context.migrations, problem, :retry)

        :ok = Sqlite3.close(other)
        assert contents(context.database) == before
        assert {:ok, %{migrated: [2]}} = solve(context.migrations, problem, :retry)
        start_supervised!(TestRepo)
        assert TestRepo.query!("SELECT id FROM notes").rows == [[1]]
      end

      test "is no problem if there is nothing to migrate and it can be read: #{lock}, #{mode}",
           context do
        migration(context.migrations, 1, "create table(:notes)")
        {:ok, _} = migrate(context.migrations)
        other = lock(context.database, unquote(mode), unquote(lock))

        if {unquote(lock), unquote(mode)} == {"EXCLUSIVE", "DELETE"} do
          {microseconds, result} = :timer.tc(fn -> migrate(context.migrations) end)
          assert {:error, %Problem{kind: :busy} = problem} = result
          # As long as the repo's own `:busy_timeout`, and not hob's 5 seconds.
          assert div(microseconds, 1_000) in 150..4_000
          :ok = Sqlite3.close(other)
          assert {:ok, %{migrated: []}} = solve(context.migrations, problem, :retry)
          start_supervised!(TestRepo)
        else
          assert {:ok, %{migrated: []}} = migrate(context.migrations)
          # The app's own repo goes on by itself too, once it can.
          start_supervised!(TestRepo)
          :ok = Sqlite3.close(other)
        end

        assert written?()
      end
    end

    test "is busy at the very first start too", context do
      migration(context.migrations, 1, "create table(:notes)")
      other = lock(context.database, "DELETE", "IMMEDIATE")
      assert {:error, %Problem{kind: :busy} = problem} = migrate(context.migrations)
      :ok = Sqlite3.close(other)
      assert {:ok, %{migrated: [1]}} = solve(context.migrations, problem, :retry)
    end

    # The one with hob's own 5 seconds.
    test "is waited for", context do
      Application.delete_env(:hob, TestRepo)
      migration(context.migrations, 1, "create table(:notes)")
      other = lock(context.database, "DELETE", "IMMEDIATE")
      update = Task.async(fn -> migrate(context.migrations) end)
      assert Task.yield(update, 1_000) == nil
      :ok = Sqlite3.close(other)
      assert {:ok, %{migrated: [1]}} = Task.await(update, 20_000)
    end

    test "is busy too if that comes just before the repo is started", context do
      migration(context.migrations, 1, "create table(:notes)")
      sql!(context.database, "CREATE TABLE old (x)")
      test = self()

      # The program that comes in between changes the mode back.
      :persistent_term.put(LateRepo, fn ->
        send(test, {:locked, lock(context.database, "DELETE", "IMMEDIATE")})
      end)

      on_exit(fn -> :persistent_term.erase(LateRepo) end)

      assert {:error, %Problem{kind: :busy} = problem} =
               Storage.migrate(LateRepo, migrations_path: context.migrations)

      # What the pool said is there for the author.
      assert problem.detail =~ "ConnectionError"
      assert_received {:locked, other}
      :ok = Sqlite3.close(other)
      :persistent_term.put(LateRepo, fn -> :ok end)

      assert {:ok, %{migrated: [1]}} =
               Storage.solve(LateRepo, problem, :retry, migrations_path: context.migrations)

      Files.leave(%{database: context.database})
    end

    test "isn't the reason why every other update fails", context do
      migration(context.migrations, 1, ~S(raise DBConnection.ConnectionError, "no such server"))
      assert {:error, %Problem{kind: :update_failed} = problem} = migrate(context.migrations)
      assert problem.detail =~ "no such server"
    end

    test "isn't the reason why every connection fails, and the real one is told", context do
      migration(context.migrations, 1, "create table(:notes)")
      Application.put_env(:hob, TestRepo, busy_timeout: 200, journal_size_limit: "1 2")
      assert {:error, %Problem{kind: :update_failed} = problem} = migrate(context.migrations)
      assert problem.detail =~ "(Exqlite.Error)"
      assert problem.detail =~ "syntax error"
    end

    test "is changed to the mode Ecto uses, also for a repo that names none", context do
      sql!(context.database, "CREATE TABLE notes (id)")
      assert Files.connect(database: context.database) == :ok
      assert sql!(context.database, "PRAGMA journal_mode") == [["wal"]]
    end

    defp lock(database, mode, lock) do
      {:ok, other} = Sqlite3.open(database)
      {:ok, statement} = Sqlite3.prepare(other, "PRAGMA journal_mode = #{mode}")
      assert {:ok, [[now]]} = Sqlite3.fetch_all(other, statement)
      assert String.upcase(now) == mode
      :ok = Sqlite3.release(other, statement)
      :ok = Sqlite3.execute(other, "BEGIN #{lock}")
      other
    end

    defp written?(tries \\ 100) do
      case TestRepo.query("INSERT INTO notes DEFAULT VALUES") do
        {:ok, _} -> true
        {:error, _} when tries > 0 -> Process.sleep(50) && written?(tries - 1)
        {:error, _} -> false
      end
    rescue
      DBConnection.ConnectionError -> tries > 0 and written?(tries - 1)
    end
  end

  test "a repo's :busy_timeout is a number, or hob's own", context do
    migration(context.migrations, 1, "create table(:notes)")
    Application.put_env(:hob, TestRepo, busy_timeout: :infinity)
    assert_raise ArgumentError, ~r/:busy_timeout/, fn -> migrate(context.migrations) end
    refute File.exists?(context.database)

    Application.put_env(:hob, TestRepo, busy_timeout: nil)
    assert {:ok, %{migrated: [1]}} = migrate(context.migrations)
    start_supervised!(TestRepo)
    assert TestRepo.query!("SELECT * FROM notes").rows == []
    assert TestRepo.config()[:busy_timeout] == 5_000
  end

  defmodule ServerRepo do
    def __adapter__, do: Ecto.Adapters.Postgres
    def config, do: [database: Path.join(System.fetch_env!("HOB_HOME"), "a_name")]
  end

  test "a repo for another kind of database is refused by name, and leaves no file", context do
    assert_raise ArgumentError, ~r/Ecto.Adapters.SQLite3.*Ecto.Adapters.Postgres/, fn ->
      Storage.migrate(ServerRepo, migrations_path: context.migrations)
    end

    refute File.exists?(Path.join(System.fetch_env!("HOB_HOME"), "a_name"))
  end

  describe "going back to a copy while another program" do
    setup :impatient

    setup context do
      migration(context.migrations, 1, "create table(:notes)")
      {:ok, _} = migrate(context.migrations)
      sql!(context.database, "INSERT INTO notes VALUES (1)")
      migration(context.migrations, 2, "create table(:tags)")
      {:ok, %{copy: copy}} = migrate(context.migrations)
      remove(context.migrations, 2)
      {:error, %Problem{kind: :newer_database} = problem} = migrate(context.migrations)
      ended()
      %{copy: copy, problem: problem}
    end

    test "has the copy locked says so, and doesn't offer to start empty instead", context do
      {:ok, other} = Sqlite3.open(context.copy)
      :ok = Sqlite3.execute(other, "BEGIN EXCLUSIVE")

      assert {:error, %Problem{kind: :busy} = busy} =
               solve(context.migrations, context.problem, :restore)

      # The file to look for is the copy.
      assert busy.text =~ context.copy
      assert {:error, %Problem{kind: :newer_database} = problem} = migrate(context.migrations)
      assert problem.copy.path == context.copy
      assert Keyword.keys(problem.choices) == [:restore]
      assert replaced(context.database) == []

      :ok = Sqlite3.close(other)
      ended()
      assert {:ok, _} = solve(context.migrations, problem, :restore)
      assert sql!(context.database, "SELECT id FROM notes") == [[1]]
    end

    @tag :unix
    test "goes on writing keeps every row it saved, and nothing of it gets into the copy",
         context do
      sql!(context.database, "PRAGMA journal_mode = DELETE")
      other = OtherCopy.start(:write_notes, [context.database])
      assert OtherCopy.next(other) == :writing
      assert {:ok, _} = restore_when_free(context)

      # It had the file open, and waited for its turn or came later.
      assert {:stopped, saved, reason} = OtherCopy.next(other)
      assert OtherCopy.next(other) == :closed
      assert reason =~ "readonly"

      # No `-journal` or `-wal` was left at either place, nor moved.
      assert [replaced] = replaced(context.database)
      assert sql!(replaced, "SELECT id FROM notes ORDER BY id") == Enum.map([1 | saved], &[&1])
      assert sql!(context.database, "SELECT id FROM notes") == [[1]]

      assert File.ls!(Path.dirname(context.database)) --
               ["app.db", "app.db.migrate.lock", "backups"] == []
    end

    for {moved, end_, kept?} <- [
          {"the old one", "", true},
          {"what SQLite keeps beside it", "-wal", false},
          {"the new one", ".new", false}
        ] do
      # SQLite on Windows opens no path over 260 characters, and this name is a part of it.
      test "is killed right before #{moved} is moved, the old one or the new is there", context do
        sql!(context.database, "PRAGMA journal_mode = DELETE")
        file = context.database <> unquote(end_)
        app = OtherCopy.start(:restore, [context.migrations, file])
        assert OtherCopy.next(app) == {:stopped_before, file}
        OtherCopy.kill(app)

        assert File.exists?(context.database) == unquote(kept?)
        assert File.exists?(context.database <> ".new")

        # The next start knows, and the restore can be finished.
        if unquote(kept?) do
          assert {:error, %Problem{kind: :newer_database} = problem} = migrate(context.migrations)
          assert replaced(context.database) == []
          ended()
          assert {:ok, _} = solve(context.migrations, problem, :restore)
        else
          assert {:ok, %{migrated: []}} = migrate(context.migrations)
        end

        assert [replaced] = replaced(context.database)
        assert Map.has_key?(contents(replaced), "tags")
        refute Map.has_key?(contents(context.database), "tags")
        assert sql!(context.database, "SELECT id FROM notes") == [[1]]
        refute File.exists?(context.database <> ".new")
      end
    end

    defp restore_when_free(context) do
      case solve(context.migrations, context.problem, :restore) do
        {:error, %Problem{kind: :busy}} -> restore_when_free(context)
        result -> result
      end
    end

    @tag skip: @root? and "root can read anything"
    @tag :unix
    test "may have it and nobody can tell isn't done", context do
      place = %{
        database: context.database,
        folder: Path.dirname(context.database),
        name: "app",
        backups: backups(context.database),
        busy_timeout: 200
      }

      File.chmod!(context.database, 0o000)
      assert {:error, {:unreadable, _reason}} = Files.replace(place, context.copy)
      assert replaced(context.database) == []
      assert File.exists?(context.database)
      File.chmod!(context.database, 0o644)
    end

    test "is in the middle of writing waits for it, and what it writes is kept", context do
      sql!(context.database, "PRAGMA journal_mode = DELETE")
      {:ok, other} = Sqlite3.open(context.database)
      :ok = Sqlite3.execute(other, "BEGIN IMMEDIATE; INSERT INTO notes VALUES (2)")

      assert {:error, %Problem{kind: :busy}} =
               solve(context.migrations, context.problem, :restore)

      assert replaced(context.database) == []
      assert Sqlite3.execute(other, "COMMIT") == :ok
      :ok = Sqlite3.close(other)

      assert {:ok, _} = solve(context.migrations, context.problem, :restore)
      assert [replaced] = replaced(context.database)
      assert sql!(replaced, "SELECT id FROM notes") == [[1], [2]]
    end
  end

  test "every problem has a title, a text and a choice for the person who has it" do
    facts = %{
      database: "/data/app.db",
      file: "/data/app.db",
      backups: "/data/backups",
      copy: nil,
      room: 12
    }

    copy = %{path: "/data/backups/app-1.db", version: 1, made_at: ~U[2026-12-28 12:00:00Z]}

    kinds = [
      :update_failed,
      :newer_database,
      :damaged,
      :unreadable,
      :not_writable,
      :disk_full,
      :busy
    ]

    for kind <- kinds, copy <- [nil, copy] do
      problem = Problem.new(kind, "detail", %{facts | copy: copy})
      assert problem.title != ""
      assert problem.text =~ ~r/\A\S.*\S\z/s
      refute problem.text =~ "detail\n"
      assert [{choice, <<_, _::binary>>} | others] = problem.choices
      assert others == if(kind == :damaged, do: [retry: "Try again"], else: [])
      assert choice == :retry or choice == if(copy, do: :restore, else: :start_empty)
      if choice == :restore, do: assert(problem.text =~ "28 December 2026")
      if choice != :retry, do: assert(problem.text =~ "/data/backups")
      # The other one may have no window that could be closed.
      if kind == :busy, do: assert(problem.text =~ "restart the computer")
      if kind == :busy, do: assert(problem.text =~ "/data/app.db")
    end
  end

  describe "with a second copy of the app" do
    for {title, first?} <- ["the first start ever": true, "an update": false] do
      test "one migrates, the other waits, and both work: #{title}", context do
        unless unquote(first?), do: sql!(context.database, "CREATE TABLE old (x)")

        # Slow enough for both to be here at once. Run twice, it would add a second row.
        migration(context.migrations, 1, """
        execute "CREATE TABLE IF NOT EXISTS runs (x)"
        execute "INSERT INTO runs VALUES (1)"
        flush()
        Process.sleep(300)
        """)

        apps =
          for name <- ["a", "b"], do: OtherCopy.start(:start_app, [context.migrations, name, 50])

        for app <- apps, do: assert(OtherCopy.next(app) == :ready)
        for app <- apps, do: OtherCopy.go(app)
        results = for app <- apps, do: OtherCopy.next(app)

        assert [[], [1]] =
                 results |> Enum.map(fn {:ok, result} -> result.migrated end) |> Enum.sort()

        for app <- apps, do: assert(OtherCopy.next(app) == :done)

        assert sql!(context.database, "SELECT x FROM runs") == [[1]]
        assert sql!(context.database, "SELECT count(*) FROM hob_settings") == [[100]]
        assert Enum.empty?(copies(context.database)) == unquote(first?)
      end
    end

    test "the copy is whole although the other one is writing", context do
      sql!(context.database, "PRAGMA journal_mode = WAL")
      sql!(context.database, "CREATE TABLE pairs (id INTEGER PRIMARY KEY, half)")
      # Makes the copying take longer than some of the other copy's transactions.
      sql!(context.database, "CREATE TABLE ballast AS SELECT randomblob(50000000) AS body")
      migration(context.migrations, 1, "create table(:notes)")
      writer = OtherCopy.start(:write_pairs, [])
      assert OtherCopy.next(writer) == :ready
      assert OtherCopy.next(writer) == :writing

      assert {:ok, %{migrated: [1], copy: copy}} = migrate(context.migrations)
      [[at_the_end]] = sql!(context.database, "SELECT count(*) FROM pairs")
      OtherCopy.go(writer)
      assert {:written, written} = OtherCopy.next(writer)

      assert %{"pairs" => {_, copied}, "ballast" => _} = contents(copy)
      assert [last, 2] = Enum.at(copied, -1)
      assert copied == for(id <- 1..last, do: [id, 2 - rem(id, 2)])
      assert last in 20..(at_the_end - 1)
      assert sql!(context.database, "SELECT count(*) FROM pairs") == [[written]]
    end

    # In WAL mode what the killed one wrote is in `app.db-wal`. In the other it is in the database
    # already, and `app.db-journal` has what was there before.
    for {mode, left} <- [wal: "-wal", delete: "-journal"] do
      test "one that is killed in the middle of an update changes nothing and blocks no one: #{mode}",
           context do
        Application.put_env(:hob, TestRepo, journal_mode: unquote(mode))
        sql!(context.database, "CREATE TABLE notes AS SELECT 'kept' AS body")
        sql!(context.database, "CREATE TABLE ballast AS SELECT randomblob(3000000) AS body")
        before = contents(context.database)
        rehearsed = Path.join(context.tmp_dir, "rehearsed")

        migration(context.migrations, 1, ~s|execute "UPDATE notes SET body = 'changed'"|)

        migration(context.migrations, 2, """
        # Too much to keep in memory, so that it is written before the end.
        execute "PRAGMA cache_size = 10"
        execute "UPDATE ballast SET body = randomblob(3000000)"
        execute "CREATE TABLE half AS SELECT randomblob(3000000) AS body"
        flush()

        if File.exists?(#{inspect(rehearsed)}) do
          Hob.TestSupport.OtherCopy.Scripts.say(:half_done)
          Hob.TestSupport.OtherCopy.Scripts.wait()
        else
          File.write!(#{inspect(rehearsed)}, "")
        end
        """)

        app = OtherCopy.start(:migrate, [context.migrations, [journal_mode: unquote(mode)]])
        assert OtherCopy.next(app) == :half_done
        OtherCopy.kill(app)

        # Left as after a power cut. The first to open it is the next start, not this test.
        assert %{size: size} = File.stat!(context.database <> unquote(left))
        assert size > 1_000_000
        migration(context.migrations, 1, ~s|execute "UPDATE notes SET body = 'better'"|)
        remove(context.migrations, 2)
        assert {:ok, %{migrated: [1], copy: copy}} = migrate(context.migrations)

        assert contents(copy) == before
        # One of a version, though the killed one had left a good copy too.
        assert copies(context.database) == [copy]
        assert sql!(context.database, "SELECT body FROM notes") == [["better"]]
        refute Map.has_key?(contents(context.database), "half")
      end
    end
  end

  # Real files and compiled migrations: 1,000 runs take minutes.
  @tag timeout: 900_000
  property "a failed update leaves the database as it was, wherever it fails", %{tmp_dir: tmp_dir} do
    check all(
            rows <- list_of(string(:printable, max_length: 8), max_length: 5),
            earlier <- integer(0..2),
            in_a_transaction? <- boolean(),
            rehearsal? <- boolean(),
            failure <-
              member_of([
                ~s|raise "boom"|,
                "throw(:boom)",
                "exit(:boom)",
                "Process.exit(self(), :kill)",
                "Map.fetch!(Process.get(:none, %{}), :boom)",
                ~s|execute "INSERT INTO nowhere VALUES (1)"|,
                ~s|execute "INSERT INTO half VALUES (NULL)"|
              ])
          ) do
      folder = Path.join(tmp_dir, "#{System.unique_integer([:positive])}")
      %{migrations: migrations, database: database} = home(folder)
      sql!(database, "CREATE TABLE notes (body)")

      if rows != [] do
        values = Enum.map_join(rows, ", ", &"(x'#{Base.encode16(&1)}')")
        sql!(database, "INSERT INTO notes VALUES #{values}")
      end

      before = contents(database)
      rehearsed = Path.join(folder, "rehearsed")
      File.write!(rehearsed, if(rehearsal?, do: "x", else: ""))

      for version <- 1..earlier//1,
          do: migration(migrations, version, "create table(:step_#{version})")

      migration(
        migrations,
        9,
        """
        execute "UPDATE notes SET body = 'gone'"
        execute "ALTER TABLE notes RENAME TO records"
        execute "CREATE TABLE half (x NOT NULL)"
        flush()
        if File.read!(#{inspect(rehearsed)}) == "x" do
          #{failure}
        else
          File.write!(#{inspect(rehearsed)}, "x")
        end
        """,
        if(in_a_transaction?, do: "", else: "@disable_ddl_transaction true")
      )

      assert {:error, %Problem{kind: :update_failed}} = migrate(migrations)
      assert contents(database) == before
      if rehearsal?, do: assert(copies(database) == [])
      for copy <- copies(database), do: assert(contents(copy) == before)

      migration(migrations, 9, "create table(:fixed)")
      assert {:ok, %{migrated: migrated}} = migrate(migrations)
      assert migrated == Enum.to_list(1..earlier//1) ++ [9]
      ended()
      # To save space. Windows may still hold a file.
      File.rm_rf(folder)
    end
  end
end

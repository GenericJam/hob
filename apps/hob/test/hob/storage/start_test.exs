defmodule Hob.Storage.StartTest do
  # HOB_HOME, the repo, its config and the app's are the whole VM's.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Hob.Test
  import Hob.TestSupport.Database

  alias Exqlite.Sqlite3
  alias Hob.Storage
  alias Hob.Storage.Files
  alias Hob.TestSupport.Gate
  alias Hob.TestSupport.OwnSettings
  alias Hob.TestSupport.TestRepo

  # As in `Hob.StorageTest`: the tests of the database have never run on Windows (#163).
  @moduletag :unix
  @moduletag :tmp_dir
  @moduletag :capture_log

  defmodule Notes do
    use Hob.Windows, otp_app: :notes_of_start_test, name: "Notes"
  end

  defmodule Main do
    use Hob.Window, title: "Notes"

    @impl Hob.Window
    def mount(%{fail: true}, _session, _socket), do: raise("no window today")

    def mount(_args, _session, socket) do
      {:ok, assign(socket, notes: TestRepo.query!("SELECT body FROM notes").rows, draft: "")}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <text>{inspect(@notes)}</text>
        <text_input id="draft" value={@draft} on_change={:draft} />
        <button id="save" on_click={:save}><text>Save</text></button>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, :draft, text}, socket), do: {:noreply, assign(socket, draft: text)}

    def handle_info({:click, :save, _info}, socket) do
      TestRepo.query!("INSERT INTO notes VALUES (?)", [socket.assigns.draft])
      {:noreply, assign(socket, notes: TestRepo.query!("SELECT body FROM notes").rows)}
    end
  end

  defmodule Witness do
    # A child of the app that needs the data, and says when it starts and ends.
    use GenServer

    def start_link(test), do: GenServer.start_link(__MODULE__, test)

    @impl GenServer
    def init({test, slow}), do: init(test, slow)
    def init(test), do: init(test, 0)

    defp init(test, slow) do
      Process.flag(:trap_exit, true)
      send(test, {:witness, :started, TestRepo.query!("SELECT body FROM notes").rows})
      {:ok, {test, slow}}
    end

    @impl GenServer
    def terminate(_reason, {test, slow}) do
      Process.sleep(slow)
      facts = %{repo: Process.whereis(TestRepo) != nil, windows: Process.whereis(Notes) != nil}
      send(test, {:witness, :ended, facts})
    end
  end

  setup %{tmp_dir: tmp_dir} do
    ignore_conflict = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)
    System.put_env("HOB_HOME", tmp_dir)
    test = self()

    Application.put_env(:notes_of_start_test, Notes,
      native: Hob.Test.Native,
      on_quit: fn -> send(test, :app_quit) end
    )

    Application.put_env(:hob, TestRepo, busy_timeout: 200)
    gate = start_supervised!(%{id: Gate, start: {Gate, :start_link, []}})
    :persistent_term.put(__MODULE__, {gate, test})
    migrations = Path.join(tmp_dir, "migrations")
    database = Storage.database_path(:hob)
    File.mkdir_p!(migrations)
    File.mkdir_p!(Path.dirname(database))

    on_exit(fn ->
      Files.leave(%{database: database})
      :persistent_term.erase(__MODULE__)
      Code.put_compiler_option(:ignore_module_conflict, ignore_conflict)
      System.delete_env("HOB_HOME")
      Application.delete_env(:hob, TestRepo)
      Application.delete_env(:notes_of_start_test, Notes)
    end)

    %{migrations: migrations, database: database, gate: gate}
  end

  # A migration calls this: the choice stands still here until the test opens the gate.
  def hold do
    {gate, test} = :persistent_term.get(__MODULE__)
    send(test, :held)
    Gate.wait(gate, :choice)
  end

  defp migration(migrations, version, up) do
    File.write!(Path.join(migrations, "#{version}_step.exs"), """
    defmodule Hob.Storage.StartTest.Step#{version} do
      use Ecto.Migration
      def up do
        #{up}
      end
    end
    """)
  end

  @notes ~s|execute("CREATE TABLE notes AS SELECT 'first' AS body")|
  @hold "Hob.Storage.StartTest.hold()"

  defp child(migrations, opts) do
    main = {:main, Main, Keyword.get(opts, :args, %{})}

    {Storage,
     Keyword.merge(
       [
         repo: TestRepo,
         windows: Notes,
         migrations_path: migrations,
         then: [{Witness, self()}, {Notes, open: [main]}]
       ],
       Keyword.delete(opts, :args)
     )}
  end

  defp start!(migrations, opts \\ []), do: start_supervised!(child(migrations, opts))

  defp eventually(fun, tries \\ 400) do
    cond do
      result = quietly(fun) ->
        result

      tries == 0 ->
        flunk("it never came to that")

      true ->
        Process.sleep(10)
        eventually(fun, tries - 1)
    end
  end

  # While the windows change, the one asked for is gone for a moment.
  defp quietly(fun) do
    fun.()
  rescue
    ArgumentError -> nil
    ExUnit.AssertionError -> nil
  catch
    :exit, _reason -> nil
  end

  defp names, do: Enum.map(Notes.list(), & &1.name)
  defp problem, do: window!(Notes, :hob_storage_problem)
  defp main, do: eventually(fn -> names() == [:main] and window!(Notes, :main) end)
  defp waiting_for(words), do: eventually(fn -> text(problem()) =~ words end)

  defp replaced(database) do
    Path.wildcard(Path.join([Path.dirname(database), "backups", "app-replaced-*.db"]))
  end

  # Brings the data into a state that `choice` is for, with a migration that holds it half way.
  defp trouble(:retry, %{migrations: migrations}) do
    migration(migrations, 1, @notes)
    migration(migrations, 2, ~s|raise "not with this data"|)
    fn -> migration(migrations, 2, @hold) end
  end

  defp trouble(:start_empty, %{migrations: migrations, database: database}) do
    File.write!(database, String.duplicate("not a database ", 500))
    migration(migrations, 1, @notes <> "\n" <> @hold)
    fn -> :ok end
  end

  defp trouble(:restore, %{migrations: migrations, database: database}) do
    backups = Path.join(Path.dirname(database), "backups")
    File.mkdir_p!(backups)
    copy = Path.join(backups, "app-1-20260101T101112000000.db")
    sql!(copy, "CREATE TABLE notes AS SELECT 'from the copy' AS body")
    sql!(copy, "CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY, inserted_at TEXT)")
    sql!(copy, "INSERT INTO schema_migrations VALUES (1, '2026-01-01T10:11:12')")
    File.write!(database, String.duplicate("not a database ", 500))
    migration(migrations, 1, @notes)
    migration(migrations, 2, @hold)
    fn -> :ok end
  end

  defp notes_after(:restore), do: [["from the copy"]]
  defp notes_after(_choice), do: [["first"]]

  # Opens the app on that trouble, and clicks. The choice is held then.
  defp in_the_middle(choice, context) do
    before_click = trouble(choice, context)
    server = start!(context.migrations)
    before_click.()
    click(problem(), {:choose, choice})
    assert_receive :held, 5_000
    waiting_for("Working on it")
    server
  end

  defp when_the_last_closes(wish) do
    config = Application.fetch_env!(:notes_of_start_test, Notes)
    config = Keyword.put(config, :on_last_window_closed, wish)
    Application.put_env(:notes_of_start_test, Notes, config)
  end

  # That the app ends with the problem's window where apps do is in `Hob.Windows.LastWindowE2ETest`: in
  # tests nothing ends by default.
  describe "the last window" do
    setup context do
      context.migrations |> migration(1, @notes)
      context.migrations |> migration(2, ~s|raise "not with this data"|)
    end

    test "isn't the problem's, when the app's own follow it", context do
      when_the_last_closes(:quit)
      start!(context.migrations)
      windows = Process.whereis(Notes)
      :ok = Hob.Windows.observe(Notes, self())
      monitor = Process.monitor(windows)
      migration(context.migrations, 2, "")
      click(problem(), {:choose, :retry})
      assert_receive {:DOWN, ^monitor, :process, ^windows, _reason}, 5_000
      assert main()
      refute_received :hob_last_window_closed
      refute_received :app_quit

      assert close_window(main()) == :closed
      assert_receive :app_quit, 5_000
    end

    test "where the app stays, a click on the Dock shows the problem again, and it can be solved",
         context do
      when_the_last_closes(:stay)
      start!(context.migrations)
      assert close_window(problem()) == :closed
      assert Notes.list() == []
      refute_received :app_quit

      send(Notes, :hob_reopen)
      eventually(fn -> names() == [:hob_storage_problem] end)
      migration(context.migrations, 2, "")
      click(problem(), {:choose, :retry})
      assert main()

      assert close_window(main()) == :closed
      send(Notes, :hob_reopen)
      assert main()
    end
  end

  describe "data that can be used" do
    test "the app's children start with it, in order, before the supervisor goes on", context do
      migration(context.migrations, 1, @notes)
      start!(context.migrations)
      assert_received {:witness, :started, [["first"]]}
      assert names() == [:main]
      assert assigns(window!(Notes, :main)).notes == [["first"]]
    end

    test "they end before the repo, the windows first", context do
      migration(context.migrations, 1, @notes)
      start!(context.migrations)
      stop_supervised!({Storage, TestRepo})
      assert_received {:witness, :ended, %{repo: true, windows: false}}
      refute Process.whereis(TestRepo)
    end

    test "the last settings are saved before the repo ends", context do
      Application.put_env(:hob, :repo, TestRepo)
      Application.put_env(:hob, TestRepo, busy_timeout: 3_000)
      on_exit(fn -> Application.delete_env(:hob, :repo) end)
      OwnSettings.stop_hobs()
      start_supervised!(Hob.Settings)
      migration(context.migrations, 1, @notes)
      start!(context.migrations)
      :ok = Hob.Settings.put(:theme, :light)
      :ok = Hob.Settings.flush()

      # Another program keeps the database for a moment, so saving takes a while.
      {:ok, db} = Sqlite3.open(context.database)
      :ok = Sqlite3.execute(db, "BEGIN IMMEDIATE")
      :ok = Hob.Settings.put(:first, true)
      # That one is being saved now, and this one has to wait for it.
      Process.sleep(50)
      :ok = Hob.Settings.put(:theme, :dark)

      release =
        Task.async(fn ->
          Process.sleep(500)
          :ok = Sqlite3.execute(db, "COMMIT")
          :ok = Sqlite3.close(db)
        end)

      stop_supervised!({Storage, TestRepo})
      Task.await(release)
      stop_supervised!(Hob.Settings)
      [[value]] = sql!(context.database, "SELECT value FROM hob_settings WHERE key = 'theme'")
      assert :erlang.binary_to_term(value) == :dark
    end

    test "after a crash of the windows the app's own open again", context do
      migration(context.migrations, 1, @notes)
      server = start!(context.migrations)
      pid = Process.whereis(Notes)
      Process.exit(pid, :kill)
      eventually(fn -> Process.whereis(Notes) not in [nil, pid] end)
      assert assigns(main()).notes == [["first"]]
      assert Process.alive?(server)
    end

    test "a crash of the repo leaves the windows, and what is typed in them", context do
      migration(context.migrations, 1, @notes)
      start!(context.migrations)
      window = change(main(), :draft, "half a thought")
      pid = Process.whereis(TestRepo)
      Process.exit(pid, :kill)
      eventually(fn -> Process.whereis(TestRepo) not in [nil, pid] end)
      assert assigns(window).draft == "half a thought"
      click(window, :save)
      assert assigns(window).notes == [["first"], ["half a thought"]]
    end

    test "after a crash of Hob.Storage's own process everything starts again", context do
      migration(context.migrations, 1, @notes)

      # As in an app: a supervisor that gives up when a child can't start again. The repo ends late.
      slow = [{Witness, {self(), 300}}, {Notes, open: [{:main, Main}]}]
      children = [child(context.migrations, then: slow)]
      options = [strategy: :one_for_one, max_restarts: 1]

      supervisor =
        start_supervised!(%{
          id: :app,
          start: {Supervisor, :start_link, [children, options]},
          restart: :temporary
        })

      [{_id, server, _type, _modules}] = Supervisor.which_children(supervisor)
      Process.exit(server, :kill)
      assert_receive {:witness, :started, _notes}
      assert_receive {:witness, :started, _notes}, 5_000
      assert assigns(main()).notes == [["first"]]
    end

    test "a window that can't open is no problem with the data", context do
      migration(context.migrations, 1, @notes)
      assert {:error, reason} = start_supervised(child(context.migrations, args: %{fail: true}))
      assert inspect(reason) =~ "no window today"
      refute Process.whereis(TestRepo)
    end
  end

  describe "a problem with the data" do
    test "is shown, and nothing that needs the data starts", context do
      trouble(:retry, context)
      log = capture_log(fn -> start!(context.migrations) end)
      assert names() == [:hob_storage_problem]
      assert text(problem()) =~ "The update didn't work with your data"
      assert text(problem()) =~ "Try again"
      assert log =~ "The update didn't work with your data"
      refute_received {:witness, _what, _facts}
      refute Process.whereis(TestRepo)
    end

    test "can have the app's own words", context do
      before_click = trouble(:retry, context)

      # Not `copy`, which stays English then.
      words = %{
        window_title: "Ein Problem",
        working: "Einen Moment",
        step: "Schritt {step} von {steps}",
        closing: "Gleich zu",
        failed: "Ging wieder nicht"
      }

      german = &%{&1 | title: "Oje", text: "Kaputt", choices: [retry: "Nochmal"], words: words}
      start!(context.migrations, texts: german)
      assert [%{title: "Ein Problem"}] = Notes.list()
      assert text(problem()) == "Oje Kaputt Nochmal"
      assert assigns(problem()).problem.words.copy == "Copy the details"

      click(problem(), {:choose, :retry})
      waiting_for("Ging wieder nicht")
      assert text(problem()) == "Oje Kaputt Ging wieder nicht Nochmal"

      before_click.()
      click(problem(), {:choose, :retry})
      assert_receive :held, 5_000
      waiting_for("Einen Moment")
      assert text(problem()) == "Oje Kaputt Einen Moment Schritt 2 von 2"
      assert close_window(problem()) == :open
      assert text(problem()) == "Oje Kaputt Gleich zu Schritt 2 von 2"
      once = ["Einen Moment", "Ging wieder nicht"]
      assert announced(problem()) == once ++ ["Einen Moment", "Gleich zu"]
      Gate.open_all(context.gate)
      assert_receive :app_quit, 5_000
    end

    test "is shown in hob's words if the app's function fails", context do
      trouble(:retry, context)
      only_damaged = fn %{kind: :damaged} = problem -> %{problem | title: "Kaputt"} end

      for texts <- [
            only_damaged,
            fn _problem -> nil end,
            fn problem -> %{problem | title: nil} end,
            fn problem -> %{problem | choices: [retry: nil]} end,
            fn problem -> %{problem | choices: [:retry]} end,
            fn problem -> %{problem | words: %{copy: :copy}} end,
            fn _problem -> throw(:out) end
          ] do
        log = capture_log(fn -> start!(context.migrations, texts: texts) end)
        assert text(problem()) =~ "The update didn't work with your data"
        assert text(problem()) =~ "Try again"
        assert log =~ "The function in texts: failed for a problem of the kind :update_failed"
        stop_supervised!({Storage, TestRepo})
      end
    end

    test "that is still there after the choice is said again, also aloud", context do
      trouble(:retry, context)
      start!(context.migrations)
      click(problem(), {:choose, :retry})
      waiting_for("That didn't work. Try again.")
      assert List.last(announced(problem())) == "That didn't work. Try again."
      assert names() == [:hob_storage_problem]
    end

    test "that makes place for another is shown in the same window", context do
      trouble(:start_empty, context)
      migration(context.migrations, 1, ~s|raise "nor with none"|)
      start!(context.migrations)
      window = problem()
      click(window, {:choose, :start_empty})
      waiting_for("The update didn't work with your data")
      assert List.last(announced(window)) == "The update didn't work with your data"
      refute text(window) =~ "That didn't work"
    end

    test "closed without a choice leaves the data alone", context do
      trouble(:start_empty, context)
      before = File.read!(context.database)
      start!(context.migrations)
      assert close_window(problem()) == :closed
      assert File.read!(context.database) == before
    end
  end

  describe "an update that takes a while" do
    setup context do
      migration(context.migrations, 1, @notes)
      migration(context.migrations, 2, @hold)
    end

    defp start_slow!(context, opts \\ []) do
      server = start!(context.migrations, [show_update_after: 50] ++ opts)
      assert_receive :held, 5_000
      server
    end

    test "is shown, with its steps, and then the app's own windows open", context do
      start_slow!(context)
      assert [%{name: :hob_storage_problem, title: "Updating your data"}] = Notes.list()
      waiting_for("Step 2 of 2")
      assert text(problem()) =~ "Your data is being updated"
      refute text(problem()) =~ "Try again"
      # Once, and not each step.
      assert announced(problem()) == ["Your data is being updated"]
      refute Process.whereis(Witness)
      refute_received {:witness, :started, _notes}

      Gate.open_all(context.gate)
      assert assigns(main()).notes == [["first"]]
      assert_received {:witness, :started, [["first"]]}
    end

    test "stays for a moment, so that it doesn't flash by", context do
      start_slow!(context)
      shown = System.monotonic_time(:millisecond)
      Gate.open_all(context.gate)
      main()
      assert System.monotonic_time(:millisecond) - shown >= 400
    end

    test "isn't shown without a screen, and the start waits for it", context do
      # Longer than a window would take to come.
      later =
        Task.async(fn ->
          Process.sleep(1_500)
          shown = Process.whereis(Notes)
          Gate.open_all(context.gate)
          shown
        end)

      start!(context.migrations)
      assert Task.await(later) == nil
      assert names() == [:main]
    end

    test "isn't stopped when its window is closed: then the app ends", context do
      start_slow!(context)
      assert close_window(problem()) == :open
      assert text(problem()) =~ "The app closes when this is done."
      refute_received :app_quit
      Gate.open_all(context.gate)
      assert_receive :app_quit, 5_000
      refute_received {:witness, :started, _notes}
      assert sql!(context.database, "SELECT version FROM schema_migrations") == [[1], [2]]
    end

    test "that fails is followed by the window with the problem", context do
      migration(context.migrations, 2, @hold <> ~s|\nraise "not with this data"|)
      start_slow!(context)
      Gate.open_all(context.gate)
      waiting_for("The update didn't work with your data")
      assert [%{title: "Problem with your data"}] = Notes.list()
      refute text(problem()) =~ "That didn't work"
      migration(context.migrations, 2, ":ok")
      click(problem(), {:choose, :retry})
      assert main()
    end

    test "goes on over a crash of the app's windows", context do
      start_slow!(context)
      pid = Process.whereis(Notes)
      Process.exit(pid, :kill)
      eventually(fn -> Process.whereis(Notes) not in [nil, pid] end)
      waiting_for("Step 2 of 2")
      Gate.open_all(context.gate)
      assert assigns(main()).notes == [["first"]]
    end

    test "begins again if it crashes itself", context do
      server = start_slow!(context)
      Process.exit(:sys.get_state(server).task.pid, :kill)
      Gate.open_all(context.gate)
      assert assigns(main()).notes == [["first"]]
      refute Process.alive?(server)
    end

    test "is shown and done also if the app has no words for it", context do
      only_damaged = fn %{kind: :damaged} = problem -> %{problem | title: "Kaputt"} end
      log = capture_log(fn -> start_slow!(context, texts: only_damaged) end)
      assert log =~ "The function in texts: failed for a problem of the kind :updating"
      assert text(problem()) =~ "Your data is being updated"
      Gate.open_all(context.gate)
      assert assigns(main()).notes == [["first"]]
    end

    test "says all of it in the app's words", context do
      german = fn %{kind: :updating} = update ->
        words = %{window_title: "Daten", step: "{step}/{steps}", closing: "Gleich zu"}
        %{update | title: "Wird umgebaut", text: "Moment", words: words}
      end

      start_slow!(context, texts: german)
      waiting_for("2/2")
      assert [%{title: "Daten"}] = Notes.list()
      assert close_window(problem()) == :open
      assert text(problem()) == "Wird umgebaut Moment Gleich zu 2/2"
      Gate.open_all(context.gate)
      assert_receive :app_quit, 5_000
    end
  end

  for choice <- [:retry, :restore, :start_empty] do
    describe "#{choice}, in the middle" do
      @describetag choice: choice

      test "two clicks do it once, and the app goes on", %{choice: choice} = context do
        in_the_middle(choice, context)
        # The button is gone by now, but this click was on its way already.
        send(Notes.whereis(:hob_storage_problem), {:click, {:choose, choice}, %{}})
        Gate.open_all(context.gate)
        assert assigns(main()).notes == notes_after(choice)
        assert_received {:witness, :started, _notes}
        refute_received {:witness, :started, _notes}
        assert length(replaced(context.database)) == if(choice == :retry, do: 0, else: 1)
      end

      test "the window stays when it is closed, and then the app ends",
           %{choice: choice} = context do
        in_the_middle(choice, context)
        window = problem()
        assert close_window(window) == :open
        assert text(window) =~ "The app closes when this is done."
        assert List.last(announced(window)) == "The app closes when this is done."
        refute_received :app_quit
        Gate.open_all(context.gate)
        assert_receive :app_quit, 5_000
        refute_received {:witness, :started, _notes}
        assert sql!(context.database, "SELECT body FROM notes") == notes_after(choice)
      end

      test "Quit waits for it too", %{choice: choice} = context do
        in_the_middle(choice, context)
        assert quit_app(problem()) == :open
        refute_received :app_quit
        Gate.open_all(context.gate)
        assert_receive :app_quit, 5_000
        assert sql!(context.database, "SELECT body FROM notes") == notes_after(choice)
      end

      test "a crash of the window doesn't touch it", %{choice: choice} = context do
        in_the_middle(choice, context)
        pid = Notes.whereis(:hob_storage_problem)
        Process.exit(pid, :kill)
        eventually(fn -> Notes.whereis(:hob_storage_problem) not in [nil, pid] end)
        waiting_for("Working on it")
        Gate.open_all(context.gate)
        assert assigns(main()).notes == notes_after(choice)
      end

      test "nor does one of the app's windows", %{choice: choice} = context do
        server = in_the_middle(choice, context)
        pid = Process.whereis(Notes)
        Process.exit(pid, :kill)
        eventually(fn -> Process.whereis(Notes) not in [nil, pid] end)
        waiting_for("Working on it")
        assert Process.alive?(server)
        Gate.open_all(context.gate)
        assert assigns(main()).notes == notes_after(choice)
      end

      test "the system may end the app, and the next start goes on",
           %{choice: choice} = context do
        in_the_middle(choice, context)
        stop_supervised!({Storage, TestRepo})
        Gate.open_all(context.gate)
        eventually(fn -> Process.whereis(TestRepo) == nil end)
        Files.leave(%{database: context.database})
        start!(context.migrations)
        assert assigns(main()).notes == notes_after(choice)
      end
    end
  end

  test "says what is wrong with its options" do
    good = [repo: TestRepo, windows: Notes]

    for {opts, words} <- [
          {[windows: Notes], ":repo"},
          {[repo: TestRepo], ":windows"},
          {good ++ [open: []], ":open"},
          {good ++ [then: Notes], "then:"},
          {good ++ [texts: "words"], "texts:"},
          {good ++ [show_update_after: "1 s"], "show_update_after:"}
        ] do
      assert_raise ArgumentError, ~r/#{words}/, fn -> Storage.child_spec(opts) end
    end
  end
end

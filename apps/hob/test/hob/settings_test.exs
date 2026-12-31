defmodule Hob.SettingsTest do
  # The repo's config, HOB_HOME and the settings process are the whole VM's.
  use ExUnit.Case, async: false
  use ExUnitProperties

  import ExUnit.CaptureLog

  alias Ecto.Adapters.SQL.Sandbox
  alias Exqlite.Sqlite3
  alias Hob.Settings
  alias Hob.Storage
  alias Hob.TestSupport.OtherCopy
  alias Hob.TestSupport.OwnSettings
  alias Hob.TestSupport.StorageGenerators
  alias Hob.TestSupport.TestRepo

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    OwnSettings.stop_hobs()
    System.put_env("HOB_HOME", tmp_dir)

    on_exit(fn ->
      System.delete_env("HOB_HOME")
      Application.delete_env(:hob, :repo)
    end)

    start_supervised!(Settings)
    :ok
  end

  defp with_repo(_context) do
    Application.put_env(:hob, :repo, TestRepo)
    {:ok, _} = Storage.migrate(TestRepo, migrations_path: "none")
    start_supervised!(TestRepo)
    :ok
  end

  defp rows(sql), do: TestRepo.query!(sql, [], log: false).rows

  # What another copy of the app does to the table, or a damaged disk.
  defp store_raw(key, blob) do
    # Makes the table.
    :ok = Settings.delete(key)
    :ok = Settings.flush()
    TestRepo.query!("INSERT INTO hob_settings VALUES (?, ?, 0)", [key, blob], log: false)
  end

  # A caller waits 200 ms for the database, and on a busy machine that can be too short. So the
  # helpers below ask for what holds in that time only of a call that took less.
  defp in_time?(milliseconds), do: milliseconds < 200

  # Stores a value and has it in the database: at once, or else when the database has answered.
  defp put_saved(key, value) do
    waited = milliseconds(fn -> :ok = Settings.put(key, value) end)
    unless in_time?(waited), do: :ok = Settings.flush()
  end

  # What another copy of the app does to the table, when this one isn't waiting for the database.
  defp change_elsewhere(sql, params) do
    :ok = Settings.flush()
    TestRepo.query!(sql, params, log: false)
  end

  # The first question after that has the new answer, and the notice is there before it. Asked too
  # late it may have the old one, but the notice still comes, and from then on the answer is new.
  defp assert_seen(key, question, expected) do
    {microseconds, answer} = :timer.tc(question)

    if in_time?(div(microseconds, 1_000)) do
      assert answer == expected
      assert_received {:hob_settings, :changed, ^key}
    else
      assert_receive {:hob_settings, :changed, ^key}, 5_000
      assert question.() == expected
    end
  end

  # Another copy of the app that is updating the database, until `release/1`.
  defp hold_database do
    {:ok, other} = Sqlite3.open(Storage.database_path(:hob))
    :ok = Sqlite3.execute(other, "BEGIN IMMEDIATE")
    other
  end

  defp release(other) do
    :ok = Sqlite3.execute(other, "COMMIT")
    :ok = Sqlite3.close(other)
  end

  @doc false
  def tell(_event, _measurements, %{query: query, result: {status, _}}, test),
    do: send(test, {:query, query, status})

  defp milliseconds(fun) do
    {microseconds, _result} = :timer.tc(fun)
    div(microseconds, 1_000)
  end

  defp exercise do
    assert Settings.get(:theme, :light) == :light
    assert Settings.all() == %{}
    assert Settings.delete(:theme) == :ok

    assert Settings.put(:theme, :dark) == :ok
    assert Settings.put("size", nil) == :ok
    assert Settings.get("theme") == :dark
    assert Settings.get(:size, 12) == nil

    assert Settings.put("theme", "sepia") == :ok
    assert Settings.all() == %{"theme" => "sepia", "size" => nil}
    assert Settings.delete(:theme) == :ok
    assert Settings.all() == %{"size" => nil}
  end

  describe "with a repo" do
    setup :with_repo

    test "stores, reads, replaces, lists and deletes, and logs none of it" do
      assert capture_log(&exercise/0) == ""
    end

    test "a value is in the database when put/2 returns, as bytes every SQLite tool leaves alone" do
      put_saved(:a, <<0, 255>>)
      blob = :erlang.term_to_binary(<<0, 255>>)
      assert rows("SELECT typeof(value), value FROM hob_settings") == [["blob", blob]]
    end

    test "a value that can't be read safely counts as missing, and the rest is still there" do
      :ok = Settings.put(:good, 1)
      big = String.duplicate("a", 1_000_000)

      bad = %{
        "unknown atom" => <<131, 119, 18, "hob_no_such_atom_1">>,
        "garbage" => <<1, 2, 3>>,
        "not bytes" => 17,
        "function" => :erlang.term_to_binary([&File.rm_rf!/1]),
        "pid" => :erlang.term_to_binary(%{pid: self()}),
        "compressed" => :erlang.term_to_binary(big, [:compressed])
      }

      log =
        capture_log(fn ->
          for {key, blob} <- bad,
              do: store_raw(key, if(is_binary(blob), do: {:blob, blob}, else: blob))

          # They are all read now, however slow the database is.
          :ok = Settings.flush()
          for {key, _blob} <- bad, do: assert(Settings.get(key, :default) == :default)
          assert Settings.all() == %{"good" => 1}
        end)

      # Once each, however often they are read.
      for {key, _blob} <- bad, do: assert([_, _] = String.split(log, inspect(key)))
    end

    test "an unusable table is logged once, and settings go on in memory" do
      TestRepo.query!("CREATE TABLE hob_settings (other)", [], log: false)

      log =
        capture_log(fn ->
          refute Settings.loaded?()

          assert_raise RuntimeError, ~r/no such column: key/, fn ->
            Settings.get(:theme, :light)
          end

          assert Settings.put(:theme, :dark) == :ok
          assert Settings.get(:theme) == :dark
          assert {:error, %{message: message}} = Settings.flush()
          assert message =~ "no such column: key"
        end)

      assert [_, _] = String.split(log, "Hob.Settings can't use the database")

      # It keeps trying, so it is saved once that is possible.
      TestRepo.query!("DROP TABLE hob_settings", [], log: false)
      assert Settings.flush() == :ok
      assert rows("SELECT key FROM hob_settings") == [["theme"]]
    end

    test "nobody waits for a database another copy keeps, and the last value is saved" do
      put_saved(:zoom, 1)
      other = hold_database()

      log =
        capture_log(fn ->
          # The first one has patience, for 200 ms. After that nobody waits. The limits are far
          # above that, for a busy machine, and below the 5 s that SQLite would wait.
          assert milliseconds(fn -> Settings.put(:zoom, 2) end) in 150..4_000

          waited =
            milliseconds(fn ->
              for n <- 3..50 do
                :ok = Settings.put(:zoom, n)
                assert Settings.get(:zoom) == n
              end
            end)

          assert waited < 4_000

          assert Settings.put(:theme, :dark) == :ok
          assert Settings.delete(:theme) == :ok
          assert Settings.all() == %{"zoom" => 50}

          # SQLite gives up after 5 seconds, and that is told.
          assert {:error, %{message: message}} = Settings.flush()
          assert message =~ ~r/busy|locked/
        end)

      assert [_, _] = String.split(log, ~s(Not saved: ["theme", "zoom"]))
      refute log =~ "[error]"
      release(other)
      assert Settings.flush() == :ok
      assert [["zoom", blob]] = rows("SELECT key, value FROM hob_settings")
      assert :erlang.binary_to_term(blob) == 50

      # And it waits for the database again.
      put_saved(:zoom, 51)
      assert [[blob]] = rows("SELECT value FROM hob_settings")
      assert :erlang.binary_to_term(blob) == 51
    end

    test "what is in the database is read even if the first thing the app does is to store" do
      :ok = Settings.put(:theme, :dark)
      stop_supervised!(Settings)
      other = hold_database()
      start_supervised!(Settings)

      assert milliseconds(fn -> :ok = Settings.put(:zoom, 2) end) < 4_000
      assert Settings.all() == %{"theme" => :dark, "zoom" => 2}
      release(other)
      assert Settings.flush() == :ok
      assert rows("SELECT count(*) FROM hob_settings") == [[2]]
    end

    test "what couldn't be saved is saved when it can be, though nobody asks" do
      TestRepo.query!("CREATE TABLE hob_settings (other)", [], log: false)
      capture_log(fn -> :ok = Settings.put(:zoom, 1) end)

      :telemetry.attach(
        self(),
        [:hob, :test_support, :test_repo, :query],
        &__MODULE__.tell/4,
        self()
      )

      on_exit(fn -> :telemetry.detach(self()) end)
      TestRepo.query!("DROP TABLE hob_settings", [], log: false)

      assert_receive {:query, "INSERT INTO hob_settings" <> _, :ok}, 5_000
      assert [["zoom", _]] = rows("SELECT key, value FROM hob_settings")
    end

    test "a value stored while an older one is being saved is saved after it" do
      :ok = Settings.put(:zoom, 1)
      other = hold_database()
      # This one's round is waiting for the database when the next one comes.
      :ok = Settings.put(:zoom, 2)
      :ok = Settings.put(:zoom, 3)
      release(other)
      assert Settings.flush() == :ok
      assert [[blob]] = rows("SELECT value FROM hob_settings")
      assert :erlang.binary_to_term(blob) == 3
      assert Settings.get(:zoom) == 3
    end

    test "a value that was being saved in a crash isn't written over a later one" do
      :ok = Settings.put(:zoom, 1)
      other = hold_database()
      :ok = Settings.put(:zoom, 2)

      :telemetry.attach(
        self(),
        [:hob, :test_support, :test_repo, :query],
        &__MODULE__.tell/4,
        self()
      )

      on_exit(fn -> :telemetry.detach(self()) end)

      ref = Process.monitor(Settings)
      Process.exit(Process.whereis(Settings), :kill)
      assert_receive {:DOWN, ^ref, _, _, :killed}

      capture_log(fn ->
        release(other)
        refute_receive {:query, "INSERT INTO hob_settings" <> _, :ok}, 300
      end)
    end

    test "what isn't saved yet is saved when the process stops" do
      other = hold_database()
      :ok = Settings.put(:zoom, 2)
      release(other)
      stop_supervised!(Settings)
      assert [["zoom"]] = rows("SELECT key FROM hob_settings")
    end

    test "what isn't saved when the repo has stopped is told" do
      other = hold_database()

      log =
        capture_log(fn ->
          :ok = Settings.put(:zoom, 2)
          stop_supervised!(TestRepo)
          stop_supervised!(Settings)
        end)

      release(other)
      assert log =~ ~s(could not save ["zoom"])
    end

    test "a setting stays when the transaction it is stored in is rolled back" do
      TestRepo.transaction(fn ->
        :ok = Settings.put(:zoom, 2)
        TestRepo.rollback(:no)
      end)

      assert Settings.flush() == :ok
      assert Settings.get(:zoom) == 2
    end

    test "what another copy of the app stores is seen at the next question, and told" do
      :ok = Settings.put(:zoom, 1)
      :ok = Settings.put(:theme, :dark)
      :ok = Settings.subscribe()

      set = "UPDATE hob_settings SET value = ? WHERE key = 'zoom'"
      change_elsewhere(set, [{:blob, :erlang.term_to_binary(2)}])
      assert_seen("zoom", fn -> Settings.get(:zoom) end, 2)

      change_elsewhere("DELETE FROM hob_settings WHERE key = 'zoom'", [])
      assert_seen("zoom", &Settings.all/0, %{"theme" => :dark})
      assert Settings.get(:zoom) == nil
      refute_received {:hob_settings, :changed, _}
    end

    @tag :unix
    test "an atom only a module not loaded yet has is found after a restart", %{tmp_dir: tmp_dir} do
      # An app as Mix runs it: modules on disk, each loaded when it is first called.
      ebin = Path.join(tmp_dir, "ebin")
      File.mkdir_p!(ebin)
      atom = "hob_late_#{System.unique_integer([:positive])}"

      [{module, beam}] =
        Code.compile_string("""
        defmodule Hob.SettingsTest.Late do
          def value, do: {:#{atom}, 1}
        end
        """)

      File.write!(Path.join(ebin, "#{module}.beam"), beam)

      File.write!(Path.join(ebin, "late.app"), """
      {application, late, [{vsn, "1"}, {modules, ['#{module}']}, {applications, [kernel]}]}.
      """)

      writer = OtherCopy.start(:put, ["late", module, :value], code_path: ebin)
      assert OtherCopy.next(writer) == :ok
      reader = OtherCopy.start(:get_with, [:late, "late"], code_path: ebin)
      assert OtherCopy.next(reader) == {String.to_existing_atom(atom), 1}
    end

    @tag :unix
    test "two copies of the app write at the same time and lose nothing", %{tmp_dir: tmp_dir} do
      other = OtherCopy.start(:start_app, [Path.join(tmp_dir, "no migrations"), "other", 200])
      assert OtherCopy.next(other) == :ready
      OtherCopy.go(other)
      assert {:ok, %{migrated: []}} = OtherCopy.next(other)
      for n <- 1..200, do: :ok = Settings.put("this-#{n}", {"this", n})
      assert OtherCopy.next(other) == :done

      expected =
        for name <- ["this", "other"], n <- 1..200, into: %{}, do: {"#{name}-#{n}", {name, n}}

      # `all/0` alone could answer without what the other copy stored last, if the database is slow.
      assert Settings.flush() == :ok
      assert Settings.all() == expected
    end

    property "any term put is read back equal, also after a restart" do
      check all(
              key <-
                one_of([
                  StorageGenerators.name(),
                  atom(:alphanumeric),
                  binary(),
                  string(:printable)
                ]),
              value <- StorageGenerators.stored_term()
            ) do
        assert Settings.put(key, value) == :ok
        assert Settings.get(key, :missing) === value
        stop_supervised!(Settings)
        start_supervised!(Settings)
        assert Settings.get(key, :missing) === value
      end
    end

    property "whatever bytes are in the table, reading gives a term or the default" do
      check all(
              value <- StorageGenerators.stored_term(),
              noise <- binary(min_length: 1, max_length: 6),
              at <- integer(0..200)
            ) do
        blob = :erlang.term_to_binary(value)
        at = rem(at, byte_size(blob))
        <<start::binary-size(^at), rest::binary>> = blob
        cut = min(byte_size(noise), byte_size(rest))
        <<_::binary-size(^cut), rest::binary>> = rest

        capture_log(fn ->
          store_raw("damaged", {:blob, start <> noise <> rest})
          read = Settings.get("damaged", :default)
          assert read == :default or Settings.put("again", read) == :ok
        end)
      end
    end
  end

  test "without a repo it all works in memory, with one warning" do
    log = capture_log(&exercise/0)
    assert [_, _] = String.split(log, "Hob.Settings has no repo")
    assert Settings.loaded?()
    assert Settings.flush() == {:error, :no_repo}
  end

  test "with a repo that isn't started nothing is said to be missing, and nothing gets lost" do
    with_repo(%{})
    :ok = Settings.put(:recent, ["a", "b"])
    :ok = Settings.put(:theme, :dark)
    stop_supervised!(Settings)
    stop_supervised!(TestRepo)

    # As in the window that says why the database can't be used. An app that got [] here and
    # stored ["c"] would write over the two that are there.
    start_supervised!(Settings)
    refute Settings.loaded?()
    assert_raise RuntimeError, ~r/repo isn't started/, fn -> Settings.get(:recent, []) end
    assert_raise RuntimeError, ~r/repo isn't started/, fn -> Settings.all() end

    # What is stored without looking counts, and is saved when the repo is there.
    assert Settings.put(:theme, :light) == :ok
    assert Settings.get(:theme) == :light
    assert Settings.flush() == {:error, :no_repo}

    start_supervised!(TestRepo)
    assert Settings.loaded?()
    assert Settings.get(:recent, []) == ["a", "b"]
    assert Settings.flush() == :ok
    stop_supervised!(Settings)
    start_supervised!(Settings)
    assert Settings.all() == %{"recent" => ["a", "b"], "theme" => :light}
  end

  test "in Ecto's sandbox what one test stores isn't there in the next" do
    on_exit(fn -> Application.delete_env(:hob, TestRepo) end)
    Application.put_env(:hob, TestRepo, pool: Sandbox)
    with_repo(%{})
    Sandbox.mode(TestRepo, :manual)

    capture_log(fn ->
      for _test <- 1..2 do
        owner = Sandbox.start_owner!(TestRepo, shared: true)
        # On a busy machine a question alone may be answered from memory.
        :ok = Settings.flush()
        assert Settings.get(:theme) == nil
        put_saved(:theme, :dark)
        assert Settings.get(:theme) == :dark
        assert rows("SELECT key FROM hob_settings") == [["theme"]]
        Sandbox.stop_owner(owner)

        # Something the test has left running asks after its end.
        assert Settings.get(:theme) == :dark
      end
    end)
  end

  test "terms that mean nothing after a restart are refused, however deep" do
    for value <- [
          self(),
          make_ref(),
          ~r/a/,
          &exercise/0,
          %{a: [1, {2, self()}]},
          %{self() => 1},
          [1 | make_ref()]
        ] do
      assert Settings.put(:a, value) == {:error, :unserializable}
    end

    capture_log(fn -> assert Settings.all() == %{} end)
  end

  test "keys are atoms or strings" do
    for key <- [nil, 1, ~c"theme", {:a, 1}] do
      assert_raise ArgumentError, fn -> Settings.get(key) end
      assert_raise ArgumentError, fn -> Settings.put(key, 1) end
      assert_raise ArgumentError, fn -> Settings.delete(key) end
      assert_raise ArgumentError, fn -> Settings.subscribe(key) end
    end
  end

  defmodule Stuck do
    # A repo whose database never answers.
    def query(_sql, _params, _opts), do: Process.sleep(:infinity)
  end

  defmodule Slow do
    # A repo whose database takes longer than the 200 ms a caller waits.
    def query(sql, params, opts) do
      Process.sleep(300)
      TestRepo.query(sql, params, opts)
    end
  end

  defmodule SlowlyFailing do
    # A repo whose database is locked, and that says so only after a while.
    def query(_sql, _params, _opts) do
      Process.sleep(600)
      {:error, %RuntimeError{message: "database is locked"}}
    end
  end

  # hob takes a repo for started when there is a process with its name.
  defp use_repo(repo) do
    start_supervised!(%{id: repo, start: {Agent, :start_link, [fn -> nil end, [name: repo]]}})
    Application.put_env(:hob, :repo, repo)
  end

  test "who asks before anything was read waits for it, also after a put/2 that didn't" do
    with_repo(%{})
    :ok = Settings.put(:theme, :dark)
    stop_supervised!(Settings)
    use_repo(Slow)
    start_supervised!(Settings)

    :ok = Settings.put(:zoom, 2)
    assert Settings.loaded?()
    assert Settings.all() == %{"theme" => :dark, "zoom" => 2}
  end

  test "a value just stored is known soon, and only the first question waits 5 seconds in vain" do
    use_repo(Stuck)
    :ok = Settings.put(:size, 1)
    assert milliseconds(fn -> assert Settings.get(:size) == 1 end) < 1_500
    refute Settings.loaded?()

    waited =
      milliseconds(fn ->
        for _ <- 1..10 do
          refute Settings.loaded?()
          assert_raise RuntimeError, ~r/it doesn't answer/, fn -> Settings.get(:zoom) end
          :ok = Settings.put(:theme, :dark)
        end
      end)

    assert waited < 1_000
  end

  test "a value stored while somebody waits for it ends that wait, and nobody waits 5 seconds again" do
    use_repo(Stuck)

    waited =
      milliseconds(fn ->
        reader = Task.async(fn -> Settings.get(:zoom) end)
        # The reader asks first.
        wait_until(fn -> :sys.get_state(Settings).round != nil end)
        :ok = Settings.put(:zoom, 2)
        assert Task.await(reader, 20_000) == 2
        refute Settings.loaded?()
        assert_raise RuntimeError, fn -> Settings.get(:other) end
      end)

    # 5 seconds together, and not for each of them.
    assert waited < 8_000
  end

  test "after an error that took long to come nobody waits for the next one" do
    use_repo(SlowlyFailing)

    capture_log(fn ->
      waited =
        milliseconds(fn ->
          for _ <- 1..10, do: assert_raise(RuntimeError, fn -> Settings.get(:zoom) end)
        end)

      assert waited < 3_000
    end)
  end

  test "a value deleted before anything was read is known to be missing" do
    use_repo(Stuck)
    :ok = Settings.delete(:zoom)
    assert Settings.get(:zoom, :default) == :default
    assert_raise RuntimeError, fn -> Settings.get(:other, :default) end
  end

  defp wait_until(fun) do
    unless fun.() do
      Process.sleep(5)
      wait_until(fun)
    end
  end

  test "what isn't saved when the database doesn't answer is told before the supervisor's patience ends" do
    use_repo(Stuck)

    log =
      capture_log(fn ->
        :ok = Settings.put(:zoom, 2)
        ref = Process.monitor(Settings)
        stop_supervised!(Settings)
        # Not `:killed`, which a supervisor does after 5 seconds, and then nothing is told.
        assert_receive {:DOWN, ^ref, :process, _pid, :shutdown}
      end)

    assert log =~ ~s(could not save ["zoom"]: it doesn't answer)
  end

  test "a repo in the config that doesn't exist is no reason to crash" do
    Application.put_env(:hob, :repo, Hob.SettingsTest.Mistyped)

    log =
      capture_log(fn ->
        :ok = Settings.put(:zoom, 2)
        assert Settings.get(:zoom) == 2
        stop_supervised!(Settings)
      end)

    assert log =~ ~s(could not save ["zoom"])
    refute log =~ "[error]"
  end

  test "what is in the settings isn't in a crash report" do
    log =
      capture_log(fn ->
        :ok = Settings.put(:token, "s3cret")
        ref = Process.monitor(Settings)
        GenServer.cast(Settings, :nobody_handles_this)
        assert_receive {:DOWN, ^ref, _, _, _}
      end)

    assert log =~ ~s(["token"])
    refute log =~ "s3cret"
  end

  describe "notices" do
    setup :with_repo

    test "come for every setting stored or deleted" do
      :ok = Settings.subscribe()
      :ok = Settings.put(:theme, :dark)
      assert_receive {:hob_settings, :changed, "theme"}
      assert Settings.get(:theme) == :dark
      :ok = Settings.delete(:theme)
      assert_receive {:hob_settings, :changed, "theme"}
      {:error, :unserializable} = Settings.put(:theme, self())
      :ok = Settings.put(:last, 1)
      assert_receive {:hob_settings, :changed, "last"}
      refute_received {:hob_settings, :changed, _}
    end

    test "come once each for the keys subscribed to, until unsubscribe/0" do
      :ok = Settings.subscribe(:theme)
      :ok = Settings.subscribe("theme")
      :ok = Settings.subscribe(:zoom)
      for key <- [:size, :theme, :zoom], do: :ok = Settings.put(key, 1)
      assert_received {:hob_settings, :changed, "zoom"}
      assert_received {:hob_settings, :changed, "theme"}
      refute_received {:hob_settings, :changed, _}

      :ok = Settings.unsubscribe()
      :ok = Settings.put(:theme, 2)
      refute_received {:hob_settings, :changed, _}
    end

    test "aren't kept for a process that has ended" do
      {pid, ref} = spawn_monitor(fn -> Settings.subscribe() end)
      assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
      :ok = Settings.unsubscribe()
      assert :sys.get_state(Settings).subscribers == %{}
    end
  end

  for repo? <- [true, false] do
    test "hob's own keys stay out of the app's way (with a repo: #{repo?})" do
      if unquote(repo?), do: with_repo(%{})

      capture_log(fn ->
        :ok = Settings.subscribe()
        :ok = Settings.put("hob.window", 1)
        :ok = Settings.put("HOB.x", 2)
        assert Settings.all() == %{"HOB.x" => 2}
        assert Settings.get("hob.window") == 1
        assert_received {:hob_settings, :changed, "HOB.x"}
        refute_received {:hob_settings, :changed, "hob.window"}

        :ok = Settings.subscribe("hob.window")
        :ok = Settings.put("hob.window", 3)
        assert_received {:hob_settings, :changed, "hob.window"}
      end)
    end
  end
end

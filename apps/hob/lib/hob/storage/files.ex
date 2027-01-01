defmodule Hob.Storage.Files do
  @moduledoc """
  The database's file, the copies beside it, and what can be wrong with either. Used by
  `Hob.Storage`, whose map of where everything is most functions here take as `place`.

    * SQLite makes the copies (`VACUUM INTO`). In WAL mode rows that are saved may still be in
      `app.db-wal` only, and another copy of the app may be writing.
    * Everything opens the database to read and write, also to read only: after a crash SQLite may
      have to repair it first, from what the app was writing.
    * SQLite closes a file when nothing refers to a connection or its statements any more, so
      those are released here at once.
    * Nothing here opens the database or the lock file with `File`: on Linux and macOS closing it
      would give up SQLite's locks. Renaming, deleting and `File.stat/1` don't open it.
  """

  alias Exqlite.Sqlite3

  # An app without a database compiles hob without it.
  @compile {:no_warn_undefined, [Exqlite.Connection, Exqlite.Sqlite3]}

  @busy_timeout 5_000
  @lock_timeout 10_000
  # For a program that is just closing the file.
  @closing_time 1_000
  # What Exqlite says when another process has what is needed, from SQLite or in its own words.
  @busy ["database is locked", "Database busy"]
  # How long a virus scanner or a backup may hold a file that is to be moved, on Windows.
  @held_time 2_000
  @kept_copies 3
  # A disk with less room than this is as good as full.
  @room 1_000_000

  @type place :: %{
          required(:database) => String.t(),
          required(:folder) => String.t(),
          required(:name) => String.t(),
          required(:backups) => String.t(),
          required(:busy_timeout) => non_neg_integer(),
          optional(atom()) => term()
        }
  @typedoc "With `file` if it isn't about the database or its folder."
  @type error ::
          {:error, {Hob.Storage.Problem.kind(), detail :: term()}}
          | {:error, {Hob.Storage.Problem.kind(), detail :: term(), file :: String.t()}}

  # ── SQLite ────────────────────────────────────────────────────────────────

  @doc """
  Gives `fun` a connection to the database at `path`, which has to be there. It waits for others as
  long as the app's repo does.
  """
  @spec open(String.t(), place(), (term() -> result)) :: result | {:error, term()}
        when result: term()
  def open(path, place, fun) do
    with {:ok, db} <- Sqlite3.open(path, mode: :readwrite) do
      try do
        :ok = Sqlite3.set_busy_timeout(db, place.busy_timeout)
        fun.(db)
      after
        Sqlite3.close(db)
      end
    end
  end

  @doc """
  Connects once as a repo with these `options` does, and waits as long as its `:busy_timeout` while
  another program has the database.

  A pool keeps to itself why it can't connect, and its callers hear only that there was no connection.
  The one step of connecting that needs the database for itself is the change to WAL mode. SQLite
  refuses that at once if anyone else is writing, whatever the `:busy_timeout`. The mode stays in the
  file, so after this the repo finds nothing in its way.
  """
  @spec connect(keyword()) :: :ok | {:error, Exception.t()}
  def connect(options) do
    timeout = busy_timeout(options)
    # The first is Ecto's default. The last is for the app's own connections.
    options =
      options
      |> Keyword.put_new(:journal_mode, :wal)
      |> Keyword.put(:busy_timeout, timeout)
      |> Keyword.delete(:before_disconnect)

    connect(options, System.monotonic_time(:millisecond) + timeout)
  end

  defp connect(options, deadline) do
    case Exqlite.Connection.connect(options) do
      {:ok, connection} ->
        Exqlite.Connection.disconnect(:done, connection)

      {:error, error} ->
        if busy?(error) and System.monotonic_time(:millisecond) < deadline do
          Process.sleep(100)
          connect(options, deadline)
        else
          {:error, error}
        end
    end
  end

  @doc "How long a repo with these `options` waits for others, in milliseconds."
  @spec busy_timeout(keyword()) :: non_neg_integer()
  def busy_timeout(options) do
    case Keyword.get(options, :busy_timeout) do
      nil ->
        @busy_timeout

      milliseconds when is_integer(milliseconds) ->
        milliseconds

      _other ->
        raise ArgumentError, "the repo's :busy_timeout must be a number of milliseconds"
    end
  end

  @doc "The rows for `sql`."
  @spec query(term(), String.t(), [term()]) :: {:ok, [[term()]]} | {:error, term()}
  def query(db, sql, params \\ []) do
    with {:ok, statement} <- Sqlite3.prepare(db, sql) do
      try do
        :ok = Sqlite3.bind(statement, params)
        Sqlite3.fetch_all(db, statement)
      after
        Sqlite3.release(db, statement)
      end
    end
  end

  # ── Who may do what ───────────────────────────────────────────────────────

  # Three kinds of lock on `app.db.migrate.lock`, an empty database of its own. They are SQLite's,
  # which work the same on every system and are gone when the process holding them is.
  #
  #   * shared: every copy of the app that uses the database, from before it first looks at it
  #     until it ends. Many can have it.
  #   * update: one at a time, but copies that use the database go on.
  #   * alone: nobody else has any of the others. Only then may the file itself be replaced.

  @doc """
  Marks the database as used by this copy of the app, until it ends or calls `leave/1`. Waits for
  a copy that is replacing it.
  """
  @spec enter(place()) :: :ok | error()
  def enter(place), do: if(entered?(place), do: :ok, else: take_shared_lock(place))

  defp take_shared_lock(place) do
    with :ok <- file(File.mkdir_p(place.folder), place),
         {:ok, lock} <- lock(place, "BEGIN") do
      # A transaction begins with the first question.
      case query(lock, "SELECT name FROM sqlite_master") do
        {:ok, _rows} ->
          :persistent_term.put({__MODULE__, place.database}, lock)

        {:error, reason} ->
          Sqlite3.close(lock)
          lock_error(reason, place)
      end
    end
  end

  @doc "Whether this copy of the app uses the database."
  @spec entered?(place()) :: boolean()
  def entered?(place), do: :persistent_term.get({__MODULE__, place.database}, nil) != nil

  @doc "Takes back `enter/1`."
  @spec leave(place()) :: :ok
  def leave(place) do
    key = {__MODULE__, place.database}
    with lock when lock != nil <- :persistent_term.get(key, nil), do: Sqlite3.close(lock)
    :persistent_term.erase(key)
    :ok
  end

  @doc "Runs `fun` while no other copy of the app updates or replaces the database."
  @spec updating(place(), (-> result)) :: result | error() when result: term()
  def updating(place, fun), do: locked(place, "BEGIN IMMEDIATE", fun)

  @doc "Runs `fun` while no other copy of the app uses the database."
  @spec alone(place(), (-> result)) :: result | error() when result: term()
  def alone(place, fun), do: locked(place, "BEGIN EXCLUSIVE", fun)

  defp locked(place, begin, fun) do
    with :ok <- file(File.mkdir_p(place.folder), place),
         {:ok, lock} <- lock(place, begin) do
      try do
        fun.()
      after
        Sqlite3.close(lock)
      end
    end
  end

  defp lock(place, begin) do
    case Sqlite3.open(lock_file(place)) do
      {:ok, lock} ->
        :ok = Sqlite3.set_busy_timeout(lock, @lock_timeout)

        # SQLite opens a file it may not write to for reading only. Every lock on it is then no
        # more than a shared one, and keeps nobody out.
        with :ok <- writable(lock_file(place)),
             :ok <- Sqlite3.execute(lock, begin) do
          {:ok, lock}
        else
          {:error, reason} ->
            Sqlite3.close(lock)
            lock_error(reason, place)
        end

      {:error, reason} ->
        lock_error(reason, place)
    end
  end

  defp lock_file(place), do: place.database <> ".migrate.lock"

  defp writable(path) do
    case File.stat(path) do
      {:ok, %{access: :read_write}} -> :ok
      {:ok, _read_only} -> {:error, :eacces}
      error -> error
    end
  end

  # The person's data isn't in the lock file, so whatever is wrong with it, the data isn't damaged.
  defp lock_error(reason, place) do
    path = lock_file(place)

    kind =
      case {why(reason, place, :unreadable), writable(path)} do
        {:damaged, _writable} -> :unreadable
        {:unreadable, {:error, _reason}} -> :not_writable
        {kind, _writable} -> kind
      end

    # Without the file it is the folder that is in the way.
    if kind in [:unreadable, :not_writable] and File.exists?(path),
      do: {:error, {kind, "#{path}: #{reason}", path}},
      else: {:error, {kind, reason}}
  end

  # ── Copies ────────────────────────────────────────────────────────────────

  @doc """
  Makes a copy of the database, which has the migrations up to `version`, and gives its path to
  `try_out`. If that returns `{:ok, _}` and leaves the copy as it was, the copy is kept.
  """
  @spec keep_copy(place(), integer(), (String.t() -> {:ok, term()} | error())) ::
          {:ok, String.t()} | error()
  def keep_copy(place, version, try_out) do
    path = Path.join(place.backups, "#{place.name}-#{version}-#{now()}.db")
    # Not one to go back to until all is well.
    unfinished = path <> ".tmp"

    result =
      with :ok <- file(File.mkdir_p(place.backups), place),
           :ok <- delete(unfinished_copies(place)),
           :ok <- copy(place.database, unfinished, place),
           {:ok, _result} <- try_out.(unfinished),
           :ok <- only_user(unfinished, place),
           do: move(unfinished, path, place)

    delete(unfinished_copies(place))
    with :ok <- result, do: {:ok, path}
  end

  @doc """
  Runs `fun`, which makes a copy and updates the database. If there is no room for that, it runs
  again without the oldest copy from earlier, and so on. The last of those is never given up.
  """
  @spec making_room(place(), (-> {:ok, result} | error())) :: {:ok, result} | error()
        when result: term()
  def making_room(place, fun), do: making_room(place, fun, place |> copies() |> Enum.reverse())

  defp making_room(place, fun, earlier) do
    with {:error, {:disk_full, _detail}} = error <- fun.() do
      # The one made just now is no use: the database is still the same.
      delete(for copy <- copies(place) -- earlier, do: copy.path)

      case earlier do
        [oldest, newer | rest] ->
          delete([oldest.path])
          making_room(place, fun, [newer | rest])

        _last ->
          error
      end
    end
  end

  @doc """
  Deletes all copies but those of the last #{@kept_copies} versions. One of each is enough: a version's data
  is only changed by an update that succeeds.
  """
  @spec delete_old_copies(place()) :: :ok
  def delete_old_copies(place) do
    copies = copies(place)
    kept = copies |> Enum.uniq_by(& &1.version) |> Enum.take(@kept_copies)
    delete(for copy <- copies -- kept, do: copy.path)
  end

  @doc """
  The newest copy with no migration after `version` that isn't damaged, or `nil`. One that another
  program has locked counts: it is there, and `Hob.Storage.solve/4` says that it is busy.
  """
  @spec copy_for(place(), integer()) :: Hob.Storage.Problem.copy() | nil
  def copy_for(place, version) do
    copy = place |> copies() |> Enum.find(&(&1.version <= version and usable?(&1.path, place)))
    copy && Map.delete(copy, :time)
  end

  defp usable?(path, place) do
    case whole(path, place) do
      :ok -> true
      {:error, reason} -> busy?(reason)
    end
  end

  defp copy(from, to, place) do
    with {:ok, _} <- open(from, place, &query(&1, "VACUUM INTO ?", [to])),
         :ok <- whole(to, place) do
      :ok
    else
      {:error, reason} -> {:error, {why(reason, place, :update_failed), reason}}
    end
  end

  @doc """
  Whether the database at `path` can be read from end to end.

  SQLite's check also names rows that break a rule of their table, such as NOT NULL. That is no
  damage: a copy has them because the database has.
  """
  @spec whole(String.t(), place()) :: :ok | {:error, term()}
  def whole(path, place) do
    with {:ok, rows} <- open(path, place, &query(&1, "PRAGMA quick_check")) do
      case Enum.filter(List.flatten(rows), &(&1 =~ "*** in database")) do
        [] -> :ok
        damage -> {:error, Enum.join(damage, "\n")}
      end
    end
  end

  # The newest first. The name tells the last migration a copy has and when it was made.
  defp copies(place) do
    copies =
      for {path, version, time, ""} <- files(place),
          [year, month, day, hour, minute, second] =
            for(
              {at, size} <- [{0, 4}, {4, 2}, {6, 2}, {9, 2}, {11, 2}, {13, 2}],
              do: time |> binary_part(at, size) |> String.to_integer()
            ),
          {:ok, made_at} <- [NaiveDateTime.new(year, month, day, hour, minute, second)] do
        %{
          path: path,
          version: String.to_integer(version),
          made_at: DateTime.from_naive!(made_at, "Etc/UTC"),
          time: time
        }
      end

    Enum.sort_by(copies, & &1.time, :desc)
  end

  # Left by a copy of the app that was killed. No one is copying now: this runs under the lock.
  defp unfinished_copies(place),
    do: for({path, _version, _time, ".tmp" <> _} <- files(place), do: path)

  defp files(place) do
    pattern = ~r/^#{Regex.escape(place.name)}-(\d+)-(\d{8}T\d{12})\.db(\.tmp.*)?$/

    for file <- list(place.backups),
        [_, version, time | rest] <- [Regex.run(pattern, file)],
        do: {Path.join(place.backups, file), version, time, Enum.join(rest)}
  end

  defp list(folder) do
    case File.ls(folder) do
      {:ok, files} -> files
      {:error, _reason} -> []
    end
  end

  defp now, do: Calendar.strftime(DateTime.utc_now(), "%Y%m%dT%H%M%S%f")

  # What can't be deleted now is found again next time.
  defp delete(files), do: Enum.each(files, &File.rm/1)

  # ── Replacing the database ────────────────────────────────────────────────

  @doc """
  Puts `copy` in the place of the database, or nothing if it is `nil`. Only for `alone/2`.

  The database is moved to the folder with the copies and not copied or deleted. So whatever
  still has it open, such as a program that isn't hob, goes on writing to a file that is kept.
  hob never deletes it there.
  """
  @spec replace(place(), String.t() | nil) :: :ok | error()
  def replace(place, copy) do
    replaced = replaced(place)
    delete_new(place)

    with :ok <- file(File.mkdir_p(place.backups), place),
         :ok <- if(copy, do: prepare(place, copy), else: :ok),
         :ok <- locking_others_out(place, fn -> move_away(place, replaced) end) do
      finish(place, replaced)
    else
      error ->
        delete_new(place)
        error
    end
  end

  # What SQLite was still writing belongs to it. Left behind, it would damage the new one.
  defp move_away(place, replaced) do
    # On Windows a file that is open can't be moved. Then nothing has changed yet.
    with :ok <- move(place.database, replaced, place),
         do: move_parts(place, replaced)
  end

  defp replaced(place), do: Path.join(place.backups, "#{place.name}-replaced-#{now()}.db")

  # Complete and whole before it gets the name that `finish_replacing/1` looks for.
  defp prepare(place, copy) do
    unfinished = new(place) <> ".tmp"

    with :ok <- copy(copy, unfinished, place),
         do: move(unfinished, new(place), place)
  end

  @doc """
  Finishes what a copy of the app that was killed while replacing the database has begun. If the
  old one is still there, it had replaced nothing, and the new one is deleted.
  """
  @spec finish_replacing(place()) :: :ok | error()
  def finish_replacing(place) do
    if not File.exists?(place.database) and
         Enum.any?([new(place) | parts(place)], &File.exists?/1),
       # Another copy of the app may start at the same time, do this first and use the database.
       do: updating(place, fn -> finish(place, replaced(place)) end),
       else: finish(place, nil)
  end

  defp finish(place, replaced) do
    cond do
      File.exists?(place.database) -> delete_new(place)
      replaced == nil -> :ok
      true -> put_new(place, replaced)
    end
  end

  # A kill can have come before the parts of the old one were moved.
  defp put_new(place, replaced) do
    with :ok <- file(File.mkdir_p(place.backups), place),
         :ok <- move_parts(place, replaced) do
      if File.exists?(new(place)),
        do: move(new(place), place.database, place),
        else: :ok
    end
  end

  defp move_parts(place, replaced) do
    Enum.reduce_while(parts(place), :ok, fn part, :ok ->
      case move(part, String.replace_prefix(part, place.database, replaced), place) do
        {:error, {_kind, :enoent}} -> {:cont, :ok}
        {:error, _problem} = error -> {:halt, error}
        :ok -> {:cont, :ok}
      end
    end)
  end

  defp parts(place), do: for(part <- ["-wal", "-shm", "-journal"], do: place.database <> part)

  defp new(place), do: place.database <> ".new"

  defp delete_new(place),
    do: delete(for end_ <- ["", ".tmp", ".tmp-journal"], do: new(place) <> end_)

  # SQLite puts everything into the one file then.
  defp only_user(path, place) do
    with {:error, reason} <- open(path, place, &leave_wal/1),
         true <- busy?(reason) do
      {:error, {:busy, "#{path} is open in another process"}}
    else
      # If SQLite can't open it, no one else has it open in earnest either.
      _left_or_unusable -> :ok
    end
  end

  # Something SQLite does only for the last one that has the file open. It says so at once.
  defp leave_wal(db, deadline \\ System.monotonic_time(:millisecond) + @closing_time) do
    with {:error, reason} = error <- query(db, "PRAGMA journal_mode = DELETE") do
      if busy?(reason) and System.monotonic_time(:millisecond) < deadline do
        Process.sleep(10)
        leave_wal(db, deadline)
      else
        error
      end
    end
  end

  # Runs `move` while no other program can write to the database or read it. One that waits for its turn
  # has the moved file open afterwards, and SQLite refuses to write to a file that isn't where it was.
  #
  # On Windows the lock has to be given up just before, since an open file can't be moved. There a
  # program that has the file open keeps it from being moved at all.
  defp locking_others_out(place, move) do
    case open(place.database, place, &move_locked(&1, :os.type(), move)) do
      {:moved, result} -> result
      :locked -> move.()
      {:error, reason} -> not_locked(why(reason, place, :unreadable), reason, move)
    end
  end

  defp move_locked(db, {:win32, _name}, _move), do: with(:ok <- lock_out(db), do: :locked)
  defp move_locked(db, _unix, move), do: with(:ok <- lock_out(db), do: {:moved, move.()})

  defp lock_out(db) do
    with {:ok, _mode} <- leave_wal(db),
         :ok <- Sqlite3.execute(db, "BEGIN EXCLUSIVE"),
         {:ok, mode} <- query(db, "PRAGMA journal_mode") do
      # In WAL mode that lock lets others read and wait to write. Somebody has just changed it back.
      if mode == [["wal"]], do: {:error, "database is locked"}, else: :ok
    end
  end

  # Nobody can write to a file that is no database, or that is read-only.
  defp not_locked(kind, _reason, move) when kind in [:damaged, :not_writable], do: move.()
  defp not_locked(kind, reason, _move), do: {:error, {kind, reason}}

  # ── Errors ────────────────────────────────────────────────────────────────

  @doc "Whether `reason`, as `why/3` takes it, says that another program has what is needed."
  @spec busy?(term()) :: boolean()
  def busy?(reason), do: reason |> words() |> String.contains?(@busy)

  @doc """
  What kind of problem `reason` is, or `otherwise` if it says nothing.

  It is an error from Exqlite, which passes on SQLite's words, or from `File`. What SQLite says
  when there is no room depends on what it was writing, so then the disk is asked.
  """
  @spec why(term(), place(), Hob.Storage.Problem.kind()) :: Hob.Storage.Problem.kind()
  def why(reason, place, otherwise) do
    cond do
      kind = reason |> words() |> kind() -> kind
      no_room?(place.folder) -> :disk_full
      # For one, a path that is too long for SQLite: over 260 characters on Windows.
      reason |> words() |> String.contains?("unable to open database") -> :unreadable
      true -> otherwise
    end
  end

  defp words(%{__struct__: Exqlite.Error, message: message}), do: message
  defp words(reason) when is_binary(reason), do: reason
  defp words(reason) when is_atom(reason), do: to_string(reason)
  defp words(_reason), do: ""

  defp kind(words) do
    cond do
      words =~ ~r/disk is full|^enospc$|^edquot$/ -> :disk_full
      String.contains?(words, @busy) -> :busy
      words =~ ~r/readonly database|^eacces$|^eperm$|^erofs$/ -> :not_writable
      words =~ ~r/not a database|is malformed|\*\*\* in database/ -> :damaged
      true -> nil
    end
  end

  defp no_room?(folder) do
    path = Path.join(folder, "hob-room-#{System.unique_integer([:positive])}")
    result = File.write(path, :binary.copy(<<0>>, @room), [:raw])
    File.rm(path)
    # The last one is a limit on the size of a file.
    result in [{:error, :enospc}, {:error, :edquot}, {:error, :efbig}]
  end

  # Windows doesn't move a file that somebody has open, and calls that the same as not being allowed to.
  defp move(from, to, place, deadline \\ System.monotonic_time(:millisecond) + @held_time) do
    result = File.rename(from, to)
    held? = match?({:win32, _}, :os.type()) and result in [{:error, :eacces}, {:error, :ebusy}]

    cond do
      held? and System.monotonic_time(:millisecond) < deadline ->
        Process.sleep(50)
        move(from, to, place, deadline)

      held? and writable?(place.folder) and writable?(Path.dirname(to)) ->
        {:error, {:busy, "#{from} is open in another program"}}

      true ->
        file(result, place)
    end
  end

  defp writable?(folder) do
    path = Path.join(folder, "hob-try-#{System.unique_integer([:positive])}")
    result = File.write(path, "")
    File.rm(path)
    result == :ok
  end

  defp file(:ok, _place), do: :ok
  defp file({:error, reason}, place), do: {:error, {why(reason, place, :not_writable), reason}}
end

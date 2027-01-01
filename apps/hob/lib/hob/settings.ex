defmodule Hob.Settings do
  @moduledoc """
  Small settings by key, kept in the app's database.

      config :hob, repo: MyApp.Repo

  Any term can be a value, except one with a pid, port, reference or function in it, and so also
  no `Regex`. What may surprise:

    * No call here holds a window up. Another copy of the app that is updating the database can
      keep it for seconds. After 200 ms every function here answers from memory instead, and
      does so at once until the database is free again. Only who asks for a value before anything
      was read, when the app has just started, can wait longer, but all who do so together not
      over 5 seconds. A value that was stored or deleted since then is known.
    * So `:ok` from `put/2` means that the value counts from now on, in this copy of the app.
      Nearly always it is in the database too. If not, it is saved as soon as that is possible,
      the last value for each key. That it couldn't be saved is logged, and `flush/0` tells.
    * A setting isn't part of the transaction it is stored in, and stays when that is rolled back.
    * `:theme` and `"theme"` are the same key, and `all/0` gives the keys as strings.
    * Keys that begin with `hob.` are hob's own. `all/0` and `subscribe/0` leave them out.
    * Without a repo everything works, but only until the app stops. That is logged once.
    * With a repo that isn't started yet, such as in the window for a `Hob.Storage.Problem`, `get/2`
      and `all/0` raise. They would have to say that a setting isn't there when it may well be, and
      an app that then stores what it made of that would write over it. `loaded?/0` tells. `put/2`
      works and is saved later.
    * Another copy of the app running at the same time sees the new value when it next asks for
      any setting. Its subscribers are told then, too.
    * Reading never makes an atom. A value with an atom this version of the app doesn't have
      counts as missing, and that is logged. An atom made while the app ran, from what somebody
      typed, is such an atom after a restart. Store that as a string.

  hob makes its table, `hob_settings`, when the first setting is stored. It is not one of the
  app's migrations.

  This process has all settings in memory. hob starts it, before the app and its repo.
  """

  use GenServer

  require Logger

  @create_table """
  CREATE TABLE IF NOT EXISTS hob_settings (
    key TEXT PRIMARY KEY NOT NULL,
    value BLOB NOT NULL,
    updated_at INTEGER NOT NULL
  )
  """

  @put """
  INSERT INTO hob_settings (key, value, updated_at) VALUES (?, ?, ?)
  ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
  """

  # In milliseconds. "How long callers wait" below says what the first two are for.
  @patience 200
  @first_patience 5_000
  @retry_after 1_000
  # Less than the 5 seconds a supervisor gives this process to stop.
  @last_patience 4_000

  @type key :: atom() | String.t()

  @doc "Starts the process. There is one, named `Hob.Settings`."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  The value stored under `key`, or `default` if there is none.

  Raises if the settings could never be read from the database, see `loaded?/0`.
  """
  @spec get(key(), term()) :: term()
  def get(key, default \\ nil) do
    case ask!({:get, name!(key)}) do
      {:ok, value} -> value
      :error -> default
    end
  end

  @doc """
  Whether the settings have been read from the database. If not, this tries to. Without a repo in
  the config there is nothing to read, and it is `true`.
  """
  @spec loaded?() :: boolean()
  def loaded?, do: GenServer.call(__MODULE__, :loaded?, :infinity)

  @doc """
  Stores `value` under `key`. From now on every process of this copy of the app gets it.

  It is saved in the database before this returns, unless that takes too long; see above and
  `flush/0`. `{:error, :unserializable}` means that it has a pid, port, reference or function in
  it, which would mean nothing after a restart.
  """
  @spec put(key(), term()) :: :ok | {:error, :unserializable}
  def put(key, value) do
    name = name!(key)

    if storable?(value) do
      change = {:put, :erlang.term_to_binary(value), value}
      GenServer.call(__MODULE__, {:change, name, change}, :infinity)
    else
      {:error, :unserializable}
    end
  end

  @doc "Deletes `key`, as `put/2` stores. It is no error if there is none."
  @spec delete(key()) :: :ok
  def delete(key), do: GenServer.call(__MODULE__, {:change, name!(key), :delete}, :infinity)

  @doc "All the app's settings, by key. Raises as `get/2` does."
  @spec all() :: %{String.t() => term()}
  def all, do: ask!(:all)

  defp ask!(question) do
    with {:not_loaded, error} <- GenServer.call(__MODULE__, question, :infinity) do
      raise "Hob.Settings can't say what is stored, because it could never read the database: " <>
              describe(error)
    end
  end

  @doc """
  Waits until everything stored so far is in the database.

  Unlike the others this can take as long as the database does, about 5 seconds if another copy
  of the app keeps it. `{Hob.Storage, ...}` calls it before the repo ends. An app that starts its
  repo itself calls it in `c:Application.prep_stop/1`: by the time hob stops, the repo has. `{:error, reason}` says why something isn't saved; it is still
  tried again. When hob stops it tries for 4 seconds more, and logs what it could not save.
  """
  @spec flush() :: :ok | {:error, :no_repo | term()}
  def flush, do: GenServer.call(__MODULE__, :flush, :infinity)

  @doc """
  Sends the calling process `{:hob_settings, :changed, key}` when any of the app's settings
  changes. `key` is a string. The new value isn't in it, since it can have changed again: read it
  with `get/2`.
  """
  @spec subscribe() :: :ok
  def subscribe, do: GenServer.call(__MODULE__, {:subscribe, self(), :all})

  @doc "The same for one key. A process can subscribe to several."
  @spec subscribe(key()) :: :ok
  def subscribe(key), do: GenServer.call(__MODULE__, {:subscribe, self(), name!(key)})

  @doc "Ends all of the calling process's subscriptions."
  @spec unsubscribe() :: :ok
  def unsubscribe, do: GenServer.call(__MODULE__, {:unsubscribe, self()})

  defp name!(key) when is_atom(key) and not is_nil(key), do: Atom.to_string(key)
  defp name!(key) when is_binary(key), do: key

  defp name!(key) do
    raise ArgumentError, "expected a setting's key, an atom or a string, got: #{inspect(key)}"
  end

  defp storable?(value)
       when is_pid(value) or is_port(value) or is_reference(value) or is_function(value),
       do: false

  defp storable?([head | tail]), do: storable?(head) and storable?(tail)
  defp storable?(value) when is_tuple(value), do: value |> Tuple.to_list() |> storable?()
  defp storable?(value) when is_map(value), do: value |> Map.to_list() |> storable?()
  defp storable?(_value), do: true

  # ── The process ───────────────────────────────────────────────────────────

  # Everything that uses the database does so in a round: a process of its own saves what isn't
  # saved yet and reads the whole table. There is one round at a time, and the first one only
  # reads. Callers wait for the first round that begins after they asked and does what they need,
  # or for as long as the rule under "How long callers wait" lets them.

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)

    {:ok,
     %{
       values: %{},
       # The table as last read, to see what has changed in it.
       rows: [],
       # What the database doesn't have yet, by name.
       unsaved: %{},
       read?: false,
       # The round that is running, `{monitor, what it saves, the callers waiting for it}`.
       round: nil,
       # The callers waiting for the next one.
       waiting: [],
       # How late the database is, see "How long callers wait": 0, @patience or @first_patience.
       late: 0,
       # What went wrong in the last round.
       error: nil,
       retry: nil,
       warned?: false,
       subscribers: %{},
       # The property test has a clock of its own.
       send_after: Keyword.get(opts, :send_after, &Process.send_after/3)
     }}
  end

  @impl GenServer
  def handle_call({:subscribe, pid, what}, _from, state) do
    {ref, wanted} =
      Map.get_lazy(state.subscribers, pid, fn -> {Process.monitor(pid), MapSet.new()} end)

    {:reply, :ok, put_in(state.subscribers[pid], {ref, MapSet.put(wanted, what)})}
  end

  def handle_call({:unsubscribe, pid}, _from, state) do
    {subscription, subscribers} = Map.pop(state.subscribers, pid)
    with {ref, _wanted} <- subscription, do: Process.demonitor(ref, [:flush])
    {:reply, :ok, %{state | subscribers: subscribers}}
  end

  def handle_call(request, from, state) do
    state = request |> change(state) |> warn_without_repo()

    cond do
      not repo_started?() ->
        {:reply, answer(request, %{state | error: :no_repo}), retry_later(state)}

      late?(request, state) ->
        # What was just stored may be what somebody waits for.
        {:reply, answer(request, state), state |> retry_later() |> let_go()}

      true ->
        {:noreply, begin_round(%{state | waiting: [{from, request} | state.waiting]})}
    end
  end

  # ── How long callers wait ─────────────────────────────────────────────────
  #
  # Nobody waits for a round that is older than 200 ms if memory has the answer, or older than 5
  # seconds if it doesn't, which is so only before the first reading. Once a round has taken 5
  # seconds, or has failed after more than 200 ms, every answer comes at once until a round has
  # succeeded; `:retry` begins one each second. So before the first reading all callers together
  # wait 5 seconds at most for a database that doesn't answer. A round that fails sooner changes
  # nothing: the next caller may ask again.
  #
  # `flush/0` is the exception. It waits for the end of a round, however long that takes.
  #
  # `late` is all there is to know for this. Only a timer of the round and the round's end change it.

  defp late?(:flush, _state), do: false

  defp late?(request, state),
    do: state.late >= if(known?(request, state), do: @patience, else: @first_patience)

  # Whether memory has the answer. Before the first reading it has what was stored or deleted.
  defp known?({:change, _name, _change}, _state), do: true
  defp known?({:get, name}, state), do: loaded?(state) or is_map_key(state.unsaved, name)
  defp known?(_question, state), do: loaded?(state)

  defp round_is_late(state, age), do: let_go(%{state | late: max(state.late, age)})

  defp round_failed(%{late: 0} = state), do: state
  defp round_failed(state), do: %{state | late: @first_patience}

  defp round_succeeded(state), do: %{state | late: 0}

  # Answers everyone who has waited long enough.
  defp let_go(%{round: {monitor, sent, callers}} = state) do
    %{
      state
      | waiting: let_go(state.waiting, state),
        round: {monitor, sent, let_go(callers, state)}
    }
  end

  defp let_go(state), do: state

  defp let_go(callers, state) do
    {late, others} = Enum.split_with(callers, fn {_from, request} -> late?(request, state) end)
    for {from, request} <- late, do: GenServer.reply(from, answer(request, state))
    others
  end

  # ── Answers ───────────────────────────────────────────────────────────────

  defp answer(:loaded?, state), do: loaded?(state)

  defp answer({:get, name}, state) do
    if known?({:get, name}, state),
      do: Map.fetch(state.values, name),
      else: {:not_loaded, state.error}
  end

  defp answer(:all, state) do
    if loaded?(state),
      do: Map.reject(state.values, fn {name, _value} -> own?(name) end),
      else: {:not_loaded, state.error}
  end

  defp answer({:change, _name, _change}, _state), do: :ok
  defp answer(:flush, %{unsaved: unsaved}) when unsaved == %{}, do: :ok
  defp answer(:flush, state), do: {:error, state.error}

  defp loaded?(state), do: state.read? or repo() == nil

  defp change({:change, name, change}, state) do
    state = %{state | unsaved: Map.put(state.unsaved, name, change)}
    update_values(state, apply_change(state.values, {name, change}), [name])
  end

  defp change(_request, state), do: state

  defp apply_change(values, {name, {:put, _blob, value}}), do: Map.put(values, name, value)
  defp apply_change(values, {name, :delete}), do: Map.delete(values, name)

  defp warn_without_repo(%{warned?: false} = state) do
    if repo() == nil do
      Logger.warning(
        "Hob.Settings has no repo (config :hob, repo: MyApp.Repo), " <>
          "so settings are gone when the app stops"
      )
    end

    %{state | warned?: repo() == nil}
  end

  defp warn_without_repo(state), do: state

  # Tells who wants to know about `stored` keys, and about all others whose value is another now.
  defp update_values(state, values, stored) do
    changed =
      for name <- Enum.uniq(Map.keys(state.values) ++ Map.keys(values)),
          Map.fetch(state.values, name) !== Map.fetch(values, name),
          do: name

    for name <- Enum.uniq(stored ++ changed),
        {pid, {_ref, wanted}} <- state.subscribers,
        name in wanted or (:all in wanted and not own?(name)),
        do: send(pid, {:hob_settings, :changed, name})

    %{state | values: values}
  end

  defp own?(name), do: String.starts_with?(name, "hob.")

  # ── Rounds ────────────────────────────────────────────────────────────────

  defp repo, do: Application.get_env(:hob, :repo)

  defp repo_started?, do: repo() != nil and Process.whereis(repo()) != nil

  defp retry_later(%{retry: nil} = state) do
    if repo() && (state.error != nil or state.unsaved != %{}),
      do: %{state | retry: state.send_after.(self(), :retry, @retry_after)},
      else: state
  end

  defp retry_later(state), do: state

  defp begin_round(%{round: nil, read?: false} = state), do: begin_round(state, %{})
  defp begin_round(%{round: nil} = state), do: begin_round(state, state.unsaved)
  defp begin_round(state), do: state

  defp begin_round(%{rows: rows} = state, changes) do
    repo = repo()
    round = fn -> exit({:round, round(repo, changes, rows)}) end
    # Linked, or an old value could still be written after this process has been started again.
    {_pid, monitor} = Process.spawn(round, [:link, :monitor])
    state.send_after.(self(), {:late, monitor, @patience}, @patience)
    %{state | round: {monitor, changes, state.waiting}, waiting: []}
  end

  @impl GenServer
  def handle_info({:DOWN, monitor, :process, _pid, reason}, %{round: {monitor, _, _}} = state) do
    {_monitor, sent, callers} = state.round
    state = end_round(reason, sent, %{state | round: nil})
    failed? = state.error != nil

    # Then there is no sense in letting anyone wait for the next round.
    {callers, waiting} =
      if failed?, do: {callers ++ state.waiting, []}, else: {callers, state.waiting}

    {done, others} =
      Enum.split_with(callers, fn {_from, request} -> failed? or done?(request, state) end)

    for {from, request} <- done, do: GenServer.reply(from, answer(request, state))
    state = %{state | waiting: others ++ waiting}

    if state.waiting != [] or (state.unsaved != %{} and not failed?),
      do: {:noreply, begin_round(state)},
      else: {:noreply, state}
  end

  def handle_info({:DOWN, _ref, :process, pid, _reason}, state),
    do: {:noreply, %{state | subscribers: Map.delete(state.subscribers, pid)}}

  def handle_info({:late, monitor, @patience}, %{round: {monitor, _, _}} = state) do
    left = @first_patience - @patience
    state.send_after.(self(), {:late, monitor, @first_patience}, left)
    {:noreply, round_is_late(state, @patience)}
  end

  def handle_info({:late, monitor, age}, %{round: {monitor, _, _}} = state),
    do: {:noreply, round_is_late(state, age)}

  # That round has ended in time.
  def handle_info({:late, _monitor, _age}, state), do: {:noreply, state}

  # The end of a round, for which there is the monitor.
  def handle_info({:EXIT, _pid, _reason}, state), do: {:noreply, state}

  def handle_info(:retry, state) do
    state = %{state | retry: nil}
    {:noreply, if(repo_started?(), do: begin_round(state), else: retry_later(state))}
  end

  defp done?({:change, name, _change}, state), do: not is_map_key(state.unsaved, name)
  defp done?(:flush, state), do: state.unsaved == %{}
  defp done?(_question, _state), do: true

  defp end_round({:round, {:ok, rows, read}}, sent, state) do
    # What was changed again in the meantime isn't saved yet.
    unsaved = Map.reject(state.unsaved, fn {name, change} -> sent[name] === change end)

    # `read` has the rows that weren't there before, or have another value.
    same = rows |> Kernel.--(rows -- state.rows) |> Enum.map(&hd/1)

    values =
      Enum.reduce(
        unsaved,
        state.values |> Map.take(same) |> Map.merge(read),
        &apply_change(&2, &1)
      )

    update_values(
      round_succeeded(%{state | rows: rows, unsaved: unsaved, read?: true, error: nil}),
      values,
      []
    )
  end

  defp end_round(reason, _sent, state) do
    error =
      case reason do
        {:round, {:error, error}} -> error
        crash -> crash
      end

    # Once, and not again every second.
    if state.error == nil do
      Logger.warning(
        "Hob.Settings can't use the database now and goes on in memory. It keeps trying. " <>
          "Not saved: #{inspect(Map.keys(state.unsaved))}. #{describe(error)}"
      )
    end

    %{state | error: error} |> round_failed() |> retry_later()
  end

  defp describe(nil), do: "it doesn't answer"
  defp describe(:no_repo), do: "the repo isn't started"
  defp describe(error) when is_exception(error), do: Exception.message(error)
  defp describe(error), do: inspect(error)

  # hob's process ends after the app's repo. What isn't saved by then is lost, and that has to be
  # told before the supervisor's own patience ends: it kills this process, and then nothing is.
  @impl GenServer
  def terminate(_reason, state) do
    deadline = System.monotonic_time(:millisecond) + @last_patience
    state = state |> await_round(deadline) |> save_the_rest(deadline)

    if state.unsaved != %{} and repo() != nil do
      Logger.warning(
        "Hob.Settings stops and could not save #{inspect(Map.keys(state.unsaved))}: " <>
          describe(state.error)
      )
    end
  end

  defp save_the_rest(%{round: nil, unsaved: unsaved} = state, deadline) when unsaved != %{} do
    if repo() == nil, do: state, else: state |> begin_round(unsaved) |> await_round(deadline)
  end

  defp save_the_rest(state, _deadline), do: state

  defp await_round(%{round: nil} = state, _deadline), do: state

  defp await_round(%{round: {monitor, sent, _callers}} = state, deadline) do
    receive do
      {:DOWN, ^monitor, :process, _pid, result} ->
        # With an error there already, `end_round/3` doesn't log that it keeps trying.
        end_round(result, sent, %{state | round: nil, error: :stopping})
    after
      max(deadline - System.monotonic_time(:millisecond), 0) -> %{state | error: nil}
    end
  end

  # What is in the settings doesn't belong in a crash report.
  @impl GenServer
  def format_status(status) do
    Map.new(status, fn
      {:state, state} -> {:state, Map.keys(state.values)}
      {:message, _message} -> {:message, :hidden}
      other -> other
    end)
  end

  # ── In a round's own process ──────────────────────────────────────────────

  defp round(repo, changes, known) do
    with :ok <- save(repo, changes),
         {:ok, rows} <- read(repo),
         do: {:ok, rows, decode(rows -- known)}
  rescue
    # Ecto raises the first if the repo isn't started and the second if it stops just then. The last
    # is for a repo in the config that doesn't exist.
    error in [RuntimeError, ArgumentError, UndefinedFunctionError] -> {:error, error}
  catch
    # The repo stopped.
    :exit, reason -> {:error, reason}
  end

  defp save(_repo, changes) when changes == %{}, do: :ok

  # Not in a transaction: one setting has nothing to do with another. When a transaction can't
  # begin, the connection is given up and an error is logged each time.
  defp save(repo, changes) do
    now = System.system_time(:second)
    with :ok <- run(repo, @create_table, []), do: save_each(repo, Map.to_list(changes), now)
  end

  # Up to the first error.
  defp save_each(_repo, [], _now), do: :ok

  defp save_each(repo, [change | changes], now) do
    with :ok <- save_change(repo, change, now), do: save_each(repo, changes, now)
  end

  defp save_change(repo, {name, {:put, blob, _value}}, now),
    do: run(repo, @put, [name, {:blob, blob}, now])

  defp save_change(repo, {name, :delete}, _now),
    do: run(repo, "DELETE FROM hob_settings WHERE key = ?", [name])

  # The app's log isn't the place for hob's queries, nor for what is in the settings.
  defp run(repo, sql, params) do
    with {:ok, _result} <- repo.query(sql, params, log: false), do: :ok
  end

  defp read(repo) do
    case repo.query("SELECT key, value FROM hob_settings", [], log: false) do
      {:ok, %{rows: rows}} -> {:ok, rows}
      {:error, error} -> if no_table?(error), do: {:ok, []}, else: {:error, error}
    end
  end

  defp no_table?(error), do: Exception.message(error) =~ "no such table: hob_settings"

  defp decode(rows) do
    for [name, blob] <- rows, {:ok, value} <- [decode(name, blob)], into: %{}, do: {name, value}
  end

  defp decode(name, blob) do
    with :error <- to_term(blob),
         :ok <- load_modules(),
         :error <- to_term(blob) do
      Logger.warning("Hob.Settings can't read the value of #{inspect(name)}, so it is left out")
      :error
    end
  end

  # `:safe` refuses atoms and functions that don't exist here. It lets through functions that
  # do, and compressed terms, of which a few bytes can fill the memory. `put/2` stores neither.
  defp to_term(<<131, 80, _::binary>>), do: :error

  defp to_term(blob) when is_binary(blob) do
    value = :erlang.binary_to_term(blob, [:safe])
    if storable?(value), do: {:ok, value}, else: :error
  rescue
    ArgumentError -> :error
  end

  defp to_term(_not_ours), do: :error

  # Under Mix a module is loaded when it is first called, and until then an atom that only it
  # mentions doesn't exist, so a setting stored yesterday would be missing today. A release
  # loads everything when it starts. This takes a second or so, once.
  defp load_modules do
    apps = Application.loaded_applications()

    if :code.get_mode() == :interactive and :persistent_term.get(__MODULE__, nil) != apps do
      apps
      |> Enum.flat_map(fn {app, _, _} -> Application.spec(app, :modules) end)
      |> :code.ensure_modules_loaded()

      :persistent_term.put(__MODULE__, apps)
    end

    :ok
  end
end

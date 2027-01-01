defmodule Hob.Storage.Start do
  @moduledoc false
  # The process of `{Hob.Storage, repo: ..., windows: ..., then: [...]}`.
  #
  # It runs one supervisor at a time: the repo with the app's own children, or only the windows with
  # what is wrong with the data. It is the one that knows how far things are, so a choice goes on
  # whatever happens to the window, and a window that comes back hears where things stand.

  use GenServer

  alias Hob.Storage
  alias Hob.Storage.Problem
  alias Hob.Storage.Window

  require Logger

  @names [:repo, :windows, :then, :texts, :migrations_path, :show_update_after]

  # How long an update takes before it is shown, and how long it is shown at least: a window that flashes
  # by tells nobody anything.
  @show_after 1_000
  @shown_for 500

  # How long a repo of the process before this one may take to end.
  @repo_ends 10_000

  # Before the repo ends, and after everything that may still change a setting.
  defmodule LastSettings do
    @moduledoc false
    use GenServer, shutdown: 10_000

    require Logger

    @spec start_link(term()) :: GenServer.on_start()
    def start_link(_arg), do: GenServer.start_link(__MODULE__, nil)

    @impl GenServer
    def init(nil) do
      Process.flag(:trap_exit, true)
      {:ok, nil}
    end

    @impl GenServer
    def terminate(_reason, nil) do
      with {:error, reason} when reason != :no_repo <- Hob.Settings.flush(),
           do: Logger.error("The last settings weren't saved: #{inspect(reason)}")
    end
  end

  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    opts = check!(opts)

    %{
      id: {Storage, opts[:repo]},
      start: {__MODULE__, :start_link, [opts]},
      type: :supervisor,
      shutdown: :infinity
    }
  end

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, check!(opts))

  defp check!(opts) do
    unless Keyword.keyword?(opts),
      do: raise(ArgumentError, "Hob.Storage takes a keyword list, got: #{inspect(opts)}")

    with [name | _] <- Keyword.keys(opts) -- @names do
      raise ArgumentError,
            "Hob.Storage has no option #{inspect(name)}. It has #{inspect(@names)}"
    end

    for name <- [:repo, :windows], not (is_atom(opts[name]) and opts[name] != nil) do
      raise ArgumentError, "Hob.Storage needs #{inspect(name)}, a module"
    end

    unless is_list(Keyword.get(opts, :then, [])),
      do: raise(ArgumentError, "then: takes a list of children, got: #{inspect(opts[:then])}")

    unless is_function(Keyword.get(opts, :texts, & &1), 1),
      do: raise(ArgumentError, "texts: takes a function with one argument, a Hob.Storage.Problem")

    :ok = check_time!(Keyword.get(opts, :show_update_after, :infinity))
    opts
  end

  defp check_time!(:infinity), do: :ok
  defp check_time!(time) when is_integer(time) and time >= 0, do: :ok

  defp check_time!(_other),
    do: raise(ArgumentError, "show_update_after: takes milliseconds or :infinity")

  # ── For the window ────────────────────────────────────────────────────────

  # Casts, because this process waits for the window while that one opens. The answer to each, and
  # what comes later, is `{:hob_storage, %{problem: _, doing: _, step: _, failed: _}}`.

  @spec watch(pid()) :: :ok
  def watch(server), do: GenServer.cast(server, {:watch, self()})

  @spec choose(pid(), Problem.t(), Problem.choice()) :: :ok
  def choose(server, problem, choice), do: GenServer.cast(server, {:choose, problem, choice})

  # The person wants the app to end, and a choice is being carried out.
  @spec quit_when_done(pid()) :: :ok
  def quit_when_done(server), do: GenServer.cast(server, :quit_when_done)

  # ── The process ───────────────────────────────────────────────────────────

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)

    state = %{
      repo: opts[:repo],
      windows: opts[:windows],
      then: Keyword.get(opts, :then, []),
      texts: Keyword.get(opts, :texts, & &1),
      storage: Keyword.take(opts, [:migrations_path]),
      stage: nil,
      problem: nil,
      task: nil,
      step: nil,
      failed: false,
      quit: false,
      window: nil,
      # Until when the window of an update stays, if there is one.
      shown_until: nil
    }

    wait_for_the_last(state.repo)
    show_after = Keyword.get_lazy(opts, :show_update_after, fn -> show_after(state.windows) end)
    %{task: %{ref: ref}} = state = run(state, &Storage.migrate(state.repo, &1))

    result =
      receive do
        {^ref, result} ->
          Process.demonitor(ref, [:flush])
          go_on(result, %{state | task: nil})

        {:DOWN, ^ref, :process, _pid, reason} ->
          {:error, reason}
      after
        show_after -> show_update(state)
      end

    with {:error, reason} <- result, do: {:stop, reason}
  end

  # Without a screen nobody waits for a window, and a test wants the repo when the app has started.
  defp show_after(windows) do
    app = Hob.Windows.App.of(windows)

    if app && Hob.Windows.App.start_options!(app, [])[:native] == Hob.Native.GPUI,
      do: @show_after,
      else: :infinity
  end

  # The update, or a choice, in a task that tells each step.
  defp run(state, fun) do
    server = self()
    opts = [on_step: &send(server, {:step, {&1, &2}})] ++ state.storage
    %{state | task: Task.async(fn -> fun.(opts) end), step: nil, failed: false}
  end

  defp show_update(state) do
    database = state.repo.config()[:database]
    backups = Path.join(Path.dirname(database), "backups")
    facts = %{database: database, file: database, copy: nil, backups: backups}
    problem = in_the_apps_words(Problem.new(:updating, "", facts), state.texts)

    with {:ok, state} <- open_window(%{state | problem: problem}) do
      {:ok, %{state | shown_until: System.monotonic_time(:millisecond) + @shown_for}}
    end
  end

  # If the process before this one was killed, its children end by themselves, the repo last.
  defp wait_for_the_last(repo) do
    with pid when is_pid(pid) <- Process.whereis(repo) do
      ref = Process.monitor(pid)

      receive do
        {:DOWN, ^ref, :process, _pid, _reason} -> :ok
      after
        # Then Hob.Storage says what is the matter.
        @repo_ends -> Process.demonitor(ref, [:flush])
      end
    end
  end

  @impl GenServer
  def handle_cast({:watch, window}, state), do: {:noreply, tell(%{state | window: window})}

  # The second click of a double click, or one on a problem that has made place for another, does
  # nothing.
  def handle_cast({:choose, problem, choice}, %{task: nil, problem: problem} = state)
      when problem != nil do
    if List.keymember?(problem.choices, choice, 0) do
      {:noreply, tell(run(state, &Storage.solve(state.repo, problem, choice, &1)))}
    else
      {:noreply, state}
    end
  end

  def handle_cast({:choose, _problem, _choice}, state), do: {:noreply, state}

  def handle_cast(:quit_when_done, %{task: nil} = state), do: {:noreply, quit(state)}
  def handle_cast(:quit_when_done, state), do: {:noreply, %{state | quit: true}}

  @impl GenServer
  def handle_info({ref, result}, %{task: %{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])

    case state.shown_until && state.shown_until - System.monotonic_time(:millisecond) do
      left when is_integer(left) and left > 0 ->
        Process.send_after(self(), {:shown, result}, left)
        {:noreply, state}

      _long_enough ->
        done(result, %{state | task: nil})
    end
  end

  def handle_info({:shown, result}, state), do: done(result, %{state | task: nil})

  def handle_info({:step, step}, %{task: %Task{}} = state),
    do: {:noreply, tell(%{state | step: step})}

  # That is no problem with the data, and the window has nothing to click.
  def handle_info(
        {:DOWN, ref, :process, _pid, reason},
        %{task: %{ref: ref}, problem: %{kind: :updating}} = state
      ),
      do: {:stop, reason, %{state | task: nil}}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task: %{ref: ref}} = state) do
    Logger.error("A choice about the data crashed")
    # It can have some of the person's data in it.
    Logger.debug(Exception.format_exit(reason))
    state = %{state | task: nil, failed: true}
    {:noreply, if(state.quit, do: quit(state), else: tell(state))}
  end

  # The supervisor has given up, or an app ended it. The one above starts all of it again, and with
  # it looks at the data again.
  def handle_info({:EXIT, stage, reason}, %{stage: stage} = state),
    do: {:stop, reason, %{state | stage: nil}}

  # A stage or a task that is done with.
  def handle_info(_message, state), do: {:noreply, state}

  @impl GenServer
  # A choice ends with this process, its task being linked. It isn't waited for: while the system
  # stops, it can't be finished, because hob starts applications for it. Wherever it is cut off, the
  # next start finishes it or finds the old data.
  def terminate(_reason, state), do: stop_stage(state)

  # The app ends now, so what the choice led to waits for the next start.
  defp done(_result, %{quit: true} = state), do: {:noreply, quit(state)}

  defp done(result, state) do
    case go_on(result, state) do
      {:ok, state} -> {:noreply, state}
      {:error, reason} -> {:stop, reason, %{state | stage: nil}}
    end
  end

  defp quit(state) do
    # The window hears first that it may close.
    state = tell(%{state | quit: true})
    # It can be gone for a moment, if it has just crashed.
    if Process.whereis(state.windows), do: state.windows.quit()
    %{state | quit: false}
  end

  # ── What runs ─────────────────────────────────────────────────────────────

  defp go_on({:ok, _updated}, state) do
    state = stop_stage(state)

    start_stage(
      [state.repo | last_settings(state.repo)] ++ state.then,
      %{state | problem: nil, failed: false, window: nil, shown_until: nil}
    )
  end

  defp go_on({:error, problem}, state) do
    problem = in_the_apps_words(problem, state.texts)
    Logger.error(problem.title)
    # It can have some of the person's data in it, and an installed app logs from :info up.
    Logger.debug(problem.detail)
    # The same again: the choice didn't help, and nothing else in the window would say so.
    same? = state.problem != nil and state.problem.kind == problem.kind
    state = %{state | problem: problem, failed: same?}

    cond do
      # The window of the update: the title of a window can't change.
      state.shown_until -> open_window(%{stop_stage(state) | window: nil, shown_until: nil})
      state.stage -> {:ok, tell(state)}
      true -> open_window(state)
    end
  end

  # The app's function runs only when something is the matter, so its author may never have seen it
  # fail. Then the person gets hob's words instead of no app at all.
  defp in_the_apps_words(problem, texts) do
    Problem.complete(texts.(problem))
  catch
    kind, value ->
      what = if is_exception(value), do: inspect(value.__struct__), else: inspect(kind)

      Logger.error(
        "The function in texts: failed for a problem of the kind #{inspect(problem.kind)}: #{what}"
      )

      # It can have the problem in it, and with it some of the person's data.
      Logger.debug(Exception.format(kind, value, __STACKTRACE__))
      problem
  end

  defp open_window(%{problem: problem} = state) do
    args = %{storage: self(), problem: problem}
    window = {:hob_storage_problem, Window, args, title: problem.words.window_title}
    # Not what the app's config says: an app in the tray stays without a window, and without its
    # data it would stay unseen.
    start_stage([{state.windows, open: [window], on_last_window_closed: :system}], state)
  end

  # An app may keep its settings elsewhere, or not at all.
  defp last_settings(repo),
    do: if(Application.get_env(:hob, :repo) == repo, do: [LastSettings], else: [])

  # In order, and they end in the reverse order: the windows before the repo. One that crashes is
  # started again alone: if that is the repo, the windows keep what somebody has typed in them.
  defp start_stage(children, state) do
    with {:ok, stage} <- Supervisor.start_link(children, strategy: :one_for_one),
         do: {:ok, %{state | stage: stage}}
  end

  defp stop_stage(%{stage: nil} = state), do: state

  defp stop_stage(%{stage: stage} = state) do
    # It can have ended by itself a moment ago.
    try do
      Supervisor.stop(stage, :shutdown, :infinity)
    catch
      :exit, _reason -> :ok
    end

    receive do: ({:EXIT, ^stage, _reason} -> :ok)
    %{state | stage: nil}
  end

  defp tell(state) do
    if state.window do
      news = Map.take(state, [:problem, :step, :failed])
      news = Map.put(news, :doing, state.task != nil)
      send(state.window, {:hob_storage, news})
    end

    state
  end
end

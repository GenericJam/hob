defmodule Hob.Window.Finishing do
  @moduledoc """
  Runs the tasks of `Hob.Socket.start_async/4` with `on_close: :finish`, which outlive their window.

  The tasks with one name of one window are a queue, a process of this module: one runs after the
  other, in the order they were started. Side by side an older save could end last and write over a
  newer one. The queue belongs to the window's name and not to its process, so after a crash, or when
  the window is closed and opened again, a new task still waits behind the old ones.

  The queues run under hob's own supervisor. They outlive the window, and `Hob.Windows` too: a write
  isn't cut off because something else crashed. `Hob.Windows` waits for them before the app stops. So an app
  is known by a reference in the child specification of its `Hob.Windows`, which a restart leaves as it
  is.

  The window's process gets each outcome as from `Hob.Window.Async`, and says when it has heard it. If it
  ends before that, the outcome goes into the log. Sent isn't heard: a window that runs its `terminate/2`
  reads nothing any more. A queue ends when all its tasks have, and all outcomes are heard or logged.
  """

  use GenServer, restart: :temporary

  require Logger

  alias Hob.Window.Async
  alias Hob.Window.CrashReport

  @queues Module.concat(__MODULE__, Queues)
  @supervisor Module.concat(__MODULE__, Supervisor)

  @type app :: reference()
  @type key :: {app(), window :: term(), name :: term()}

  @doc "What hob's application starts for this."
  @spec children() :: [Supervisor.module_spec() | Supervisor.child_spec()]
  def children,
    do: [{Registry, keys: :unique, name: @queues}, {DynamicSupervisor, name: @supervisor}]

  @doc "Whether hob's application runs, and with it what the tasks need."
  @spec started?() :: boolean()
  def started?, do: Process.whereis(@queues) != nil

  @doc """
  Runs `fun` once all tasks with this key that were started before have ended. The calling process
  gets `{Hob.Window.Async, token, outcome}`. Returns the queue.
  """
  @spec start(key(), reference(), (-> term())) :: pid()
  def start(key, token, fun) do
    task = %{
      token: token,
      fun: fun,
      owner: self(),
      # Whether its window has ended.
      alone?: false,
      # An Ecto sandbox finds the test by them, as with a `Task`.
      callers: [self() | Process.get(:"$callers", [])],
      shown?: CrashReport.reasons_shown?()
    }

    queue =
      case DynamicSupervisor.start_child(@supervisor, {__MODULE__, key}) do
        {:ok, queue} -> queue
        {:error, {:already_started, queue}} -> queue
      end

    if add(queue, task), do: queue, else: start(key, token, fun)
  end

  # It may just have ended, as its last task had.
  defp add(queue, task) do
    GenServer.call(queue, {:add, task}, :infinity)
  catch
    :exit, {reason, {GenServer, :call, _args}} when reason in [:normal, :noproc, :shutdown] ->
      false
  end

  @doc "Ends the task, or takes it out of the queue. Its outcome isn't told."
  @spec cancel(pid(), reference()) :: :ok
  def cancel(queue, token), do: GenServer.cast(queue, {:cancel, token})

  @doc "Says that the calling process has the outcome of the task."
  @spec heard(pid(), reference()) :: :ok
  def heard(queue, token), do: GenServer.cast(queue, {:heard, token})

  @doc "The queues of an app, or of one window in it, that aren't done."
  @spec running(app(), term()) :: [pid()]
  def running(app, window \\ :_) do
    # In a script hob's application may not be started, and it may stop before an app that doesn't
    # name it. There are no tasks then, and the app has to quit all the same.
    if started?(),
      do: Registry.select(@queues, [{{{app, window, :_}, :"$1", :_}, [], [:"$1"]}]),
      else: []
  end

  @doc "Ends a queue because the app stops. The log says what wasn't done."
  @spec stop(pid()) :: :ok
  def stop(queue), do: GenServer.cast(queue, :stop)

  @doc """
  Waits until the queues have ended. Those that haven't after `timeout` ms are stopped.
  """
  @spec await([pid()], timeout()) :: :ok
  def await(queues, timeout) do
    late = late(queues, timeout)
    Enum.each(late, &stop/1)
    [] = late(late, :infinity)
    :ok
  end

  @doc "Waits until the queues have ended, for `timeout` ms at most, and returns those that haven't."
  @spec late([pid()], timeout()) :: [pid()]
  def late(queues, timeout) do
    deadline = if timeout != :infinity, do: now() + timeout
    monitors = for queue <- queues, do: {queue, Process.monitor(queue)}
    for {queue, monitor} <- monitors, not ended?(monitor, left(deadline)), do: queue
  end

  defp ended?(monitor, timeout) do
    receive do
      {:DOWN, ^monitor, :process, _queue, _reason} -> true
    after
      timeout ->
        Process.demonitor(monitor, [:flush])
        false
    end
  end

  defp left(nil), do: :infinity
  defp left(deadline), do: max(deadline - now(), 0)
  defp now, do: System.monotonic_time(:millisecond)

  # ── The queue ─────────────────────────────────────────────────────────────

  @doc false
  def start_link(key),
    do: GenServer.start_link(__MODULE__, key, name: {:via, Registry, {@queues, key}})

  @impl GenServer
  def init({_app, window, name}) do
    Process.flag(:trap_exit, true)
    # `unheard` has the tasks whose outcome was sent, with it, the first first.
    {:ok, %{window: window, name: name, running: nil, waiting: [], unheard: []}}
  end

  @impl GenServer
  def handle_call({:add, task}, _from, state) do
    task = Map.put(task, :monitor, Process.monitor(task.owner))
    {:reply, true, run_next(%{state | waiting: state.waiting ++ [task]})}
  end

  @impl GenServer
  def handle_cast({:cancel, token}, %{running: {%{token: token}, worker}} = state) do
    kill(worker)
    next(state)
  end

  # It may have ended by now.
  def handle_cast({:cancel, token}, state) do
    waiting = Enum.reject(state.waiting, &(&1.token == token))
    handle_cast({:heard, token}, %{state | waiting: waiting})
  end

  def handle_cast({:heard, token}, state) do
    {heard, unheard} = Enum.split_with(state.unheard, fn {task, _} -> task.token == token end)
    for {task, _outcome} <- heard, do: Process.demonitor(task.monitor, [:flush])
    done(%{state | unheard: unheard})
  end

  def handle_cast(:stop, state), do: {:stop, :shutdown, state}

  @impl GenServer
  def handle_info({:outcome, worker, outcome}, %{running: {task, worker}} = state) do
    forget(worker)
    task |> tell(outcome, state) |> next()
  end

  # The function ended its process, or something it was linked to did.
  def handle_info({:EXIT, worker, reason}, %{running: {task, worker}} = state),
    do: task |> tell({:exit, reason}, state) |> next()

  # Each task has a monitor, so this comes for each.
  def handle_info({:DOWN, monitor, :process, _owner, _reason}, state) do
    alone = &if &1.monitor == monitor, do: %{&1 | alone?: true}, else: &1
    {lost, unheard} = Enum.split_with(state.unheard, fn {task, _} -> task.monitor == monitor end)
    for {task, outcome} <- lost, do: log(task, outcome, state)
    running = with {task, worker} <- state.running, do: {alone.(task), worker}
    waiting = Enum.map(state.waiting, alone)
    done(%{state | unheard: unheard, running: running, waiting: waiting})
  end

  def handle_info(_late, state), do: {:noreply, state}

  @impl GenServer
  def terminate(reason, %{unheard: [{task, outcome} | unheard]} = state) do
    log(task, outcome, state)
    terminate(reason, %{state | unheard: unheard})
  end

  def terminate(_reason, %{running: nil}), do: :ok

  def terminate(_reason, %{running: {task, worker}} = state) do
    kill(worker)
    CrashReport.show_reasons(task.shown?)

    never =
      case length(state.waiting) do
        0 -> ""
        count -> "; #{count} more with this name never began"
      end

    Logger.warning(
      "[hob] #{described(state)} was ended before it was done: the app stops, and its time was up" <>
        never
    )
  end

  @impl GenServer
  def format_status(status) do
    CrashReport.format_status(status, %{waiting: length(status[:state][:waiting] || [])})
  end

  defp next(state), do: done(run_next(%{state | running: nil}))

  defp done(%{running: nil, unheard: []} = state), do: {:stop, :normal, state}
  defp done(state), do: {:noreply, state}

  defp run_next(%{running: nil, waiting: [task | waiting]} = state) do
    queue = self()
    what = described(task, state)

    {:ok, worker} =
      Task.start_link(fn ->
        Process.put(:"$callers", task.callers)
        CrashReport.show_reasons(task.shown?)
        send(queue, {:outcome, self(), Async.call(task.fun, what)})
      end)

    %{state | running: {task, worker}, waiting: waiting}
  end

  defp run_next(state), do: state

  defp tell(%{alone?: true} = task, outcome, state) do
    log(task, outcome, state)
    state
  end

  defp tell(task, outcome, state) do
    send(task.owner, {Async, task.token, outcome})
    %{state | unheard: state.unheard ++ [{task, outcome}]}
  end

  defp log(task, outcome, state), do: log(outcome, described(task, state))

  defp log({:ok, :error}, what), do: log_error(:error, what)
  defp log({:ok, result}, what) when elem(result, 0) == :error, do: log_error(result, what)

  defp log({:ok, _result}, what),
    do: Logger.info("[hob] #{what} finished after its window had closed")

  # What the function raised is in the log already.
  defp log({:exit, reason}, what) do
    {reason, metadata} = CrashReport.report(fn -> CrashReport.format(reason) end)
    Logger.error("[hob] #{what} failed after its window had closed: " <> reason, metadata)
  end

  defp log_error(result, what) do
    {result, metadata} = CrashReport.report(fn -> CrashReport.format(result) end)

    Logger.error(
      "[hob] #{what} ended after its window had closed, and gave an error: " <> result,
      metadata
    )
  end

  defp described(task, state) do
    CrashReport.show_reasons(task.shown?)
    described(state)
  end

  defp described(%{window: window, name: name}) do
    "the task #{inspect(CrashReport.name(name))} of window #{inspect(CrashReport.name(window))}"
  end

  defp kill(worker) do
    Process.exit(worker, :kill)

    receive do
      {:EXIT, ^worker, _reason} -> :ok
    end
  end

  defp forget(worker) do
    receive do
      {:EXIT, ^worker, _reason} -> :ok
    end
  end
end

defmodule Hob.Window.Async do
  @moduledoc """
  The process protocol behind `Hob.Socket.start_async/4` and `Hob.Socket.cancel_async/3`. A task that is
  to finish when the window closes runs in `Hob.Window.Finishing`; here is what the window knows of it.

  Adapted from `Mob.Screen.Async`. Each task is two processes. The runner is linked to the
  window, traps exits and only reports. The worker is linked to the runner and runs the
  function. So a raise, a throw, an exit and an exit signal from a process the function
  linked to all reach the window as a message, and the worker dies with its window even
  when the window exits `:normal` or the worker traps exits.

  Two things differ from mob. The running tasks are the window's own state, not part of the
  socket, so going back to an older socket after a failed render can't bring back a task
  that has ended. And a failing function is caught and logged here, in production without its
  message or arguments: `Task` would log both, and they can hold assigns.
  """

  require Logger

  alias Hob.Window.CrashReport
  alias Hob.Window.Finishing

  @type outcome :: {:ok, term()} | {:exit, term()}
  @type task :: %{
          name: term(),
          pid: pid(),
          monitor: reference(),
          token: reference(),
          finishes?: boolean()
        }
  @typedoc "By name, and those that finish by `{:finishes, token}`: there can be several with a name."
  @type tasks :: %{optional(term()) => task()}
  @type result :: :unknown | :dropped | {:deliver, term(), outcome(), tasks()}

  @doc "Starts `fun` under `name`, replacing any task already running under that name."
  @spec start(tasks(), term(), (-> term())) :: tasks()
  def start(tasks, name, fun) when is_function(fun, 0) do
    tasks = replace(tasks, name)
    owner = self()
    token = make_ref()
    shown? = CrashReport.reasons_shown?()
    {:ok, pid} = Task.start_link(fn -> run(owner, token, fun, shown?) end)

    Map.put(tasks, name, entry(name, pid, token, false))
  end

  @doc "Starts `fun` in the queue of `key`, whose tasks run to their end whatever becomes of the window."
  @spec start_finishing(tasks(), Finishing.key(), (-> term())) :: tasks()
  def start_finishing(tasks, {_app, _window, name} = key, fun) when is_function(fun, 0) do
    token = make_ref()
    queue = Finishing.start(key, token, fun)
    tasks |> replace(name) |> Map.put({:finishes, token}, entry(name, queue, token, true))
  end

  defp entry(name, pid, token, finishes?) do
    %{
      name: name,
      pid: pid,
      monitor: Process.monitor(pid),
      token: token,
      finishes?: finishes?,
      # They were started in this order.
      nth: System.unique_integer([:monotonic])
    }
  end

  defp replace(tasks, name) do
    with %{^name => entry} <- tasks, do: stop(entry, {:shutdown, :replaced})
    Map.delete(tasks, name)
  end

  @doc "Stops the tasks running under `name` and queues `{:exit, reason}` of each for `handle_async/3`."
  @spec cancel(tasks(), term(), term()) :: tasks()
  def cancel(tasks, name, reason) do
    named =
      tasks
      |> Enum.filter(fn {_key, entry} -> entry.name === name end)
      |> Enum.sort_by(fn {_key, entry} -> entry.nth end)

    # The last first: if the one that runs ended before those behind it, the next would begin.
    for {_key, entry} <- Enum.reverse(named) do
      # The runner always gets a signal it can trap, so it kills the worker whatever
      # `reason` is; `reason` only goes to handle_async/3.
      if entry.finishes?,
        do: Finishing.cancel(entry.pid, entry.token),
        else: stop(entry, {:shutdown, :cancel})
    end

    Enum.reduce(named, tasks, fn {key, entry}, tasks ->
      # The runner may still send a result after this. Moving the entry to a new token
      # drops it, so a cancelled task never reports `{:ok, _}`.
      token = make_ref()
      send(self(), {__MODULE__, token, {:exit, reason}})
      %{tasks | key => %{entry | token: token}}
    end)
  end

  @doc "The names of the tasks that end with the window."
  @spec ending(tasks()) :: [term()]
  def ending(tasks), do: for({_key, %{finishes?: false, name: name}} <- tasks, do: name)

  @doc "Stops every task that ends with the window, and returns once their processes have ended."
  @spec stop_all(tasks()) :: :ok
  def stop_all(tasks) do
    monitors =
      for {_name, %{finishes?: false} = entry} <- tasks do
        monitor = Process.monitor(entry.pid)
        stop(entry, {:shutdown, :window_ends})
        monitor
      end

    for monitor <- monitors do
      receive do
        {:DOWN, ^monitor, :process, _pid, _reason} -> :ok
      end
    end

    :ok
  end

  @doc "Takes a task's result, `:DOWN` or `:EXIT` message; any other message is `:unknown`."
  @spec handle_message(term(), tasks()) :: result()
  def handle_message({__MODULE__, token, outcome}, tasks) do
    deliver(tasks, :token, token, outcome, :dropped)
  end

  # Only a runner killed from outside ends without reporting. Its link and its monitor both
  # say so; the first to arrive is delivered and forget/1 drops the other.
  def handle_message({:DOWN, monitor, :process, _pid, reason}, tasks) do
    deliver(tasks, :monitor, monitor, {:exit, reason}, :unknown)
  end

  def handle_message({:EXIT, pid, reason}, tasks) do
    deliver(tasks, :pid, pid, {:exit, reason}, :unknown)
  end

  def handle_message(_message, _tasks), do: :unknown

  defp deliver(tasks, key, value, outcome, otherwise) do
    case Enum.find(tasks, fn {_name, entry} -> entry[key] == value end) do
      {key, entry} ->
        if entry.finishes?, do: Finishing.heard(entry.pid, entry.token)
        forget(entry)
        {:deliver, entry.name, outcome, Map.delete(tasks, key)}

      nil ->
        otherwise
    end
  end

  defp run(owner, token, fun, shown?) do
    Process.flag(:trap_exit, true)

    # A :normal exit by the window before the line above was ignored, not queued, and the
    # worker would run on with nobody to report to.
    unless Process.alive?(owner), do: exit(:normal)

    runner = self()

    {:ok, worker} =
      Task.start_link(fn ->
        CrashReport.show_reasons(shown?)
        send(runner, {:outcome, call(fun, "a start_async/4 task")})
      end)

    receive do
      {:outcome, outcome} -> send(owner, {__MODULE__, token, outcome})
      {:EXIT, ^worker, reason} -> send(owner, {__MODULE__, token, {:exit, reason}})
      {:EXIT, ^owner, _reason} -> kill(worker)
    end
  end

  # Ends after the worker, so that whoever waits for the runner has waited for both.
  defp kill(worker) do
    Process.exit(worker, :kill)

    receive do
      {:EXIT, ^worker, _reason} -> :ok
    end
  end

  @doc """
  What `fun` gives. The log says why it failed, with `what` it was. The `{:exit, reason}` is the one a
  crashed Task would exit with.
  """
  @spec call((-> term()), String.t()) :: outcome()
  def call(fun, what) do
    {:ok, fun.()}
  catch
    :exit, reason ->
      unless CrashReport.stopped?(reason), do: log_failure(what, :exit, reason, __STACKTRACE__)
      {:exit, reason}

    :error, error ->
      log_failure(what, :error, error, __STACKTRACE__)
      {:exit, {error, __STACKTRACE__}}

    :throw, value ->
      log_failure(what, :throw, value, __STACKTRACE__)
      {:exit, {{:nocatch, value}, __STACKTRACE__}}
  end

  defp log_failure(what, kind, reason, stacktrace) do
    {failure, metadata} =
      CrashReport.report(fn -> CrashReport.format_caught(kind, reason, stacktrace) end)

    Logger.error("[hob] #{what} failed: " <> failure, metadata)
  end

  defp stop(entry, reason) do
    forget(entry)
    Process.exit(entry.pid, reason)
    flush_result(entry.token)
  end

  # After unlink/1 no exit signal can arrive from the runner, but one may be queued already.
  defp forget(%{pid: pid, monitor: monitor}) do
    Process.demonitor(monitor, [:flush])
    Process.unlink(pid)

    receive do
      {:EXIT, ^pid, _reason} -> :ok
    after
      0 -> :ok
    end
  end

  defp flush_result(token) do
    receive do
      {__MODULE__, ^token, _outcome} -> :ok
    after
      0 -> :ok
    end
  end
end

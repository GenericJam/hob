defmodule Hob.Inspector.DialogAnswers do
  @moduledoc false
  # The answers an agent queued for the next dialogs for files of a `Hob.Windows`
  # (`Hob.Inspector.file_chooser/3`). A window takes one itself as it asks, and so waits for nobody:
  # they are in an ETS table, keyed by `{windows, number}` and owned by one process (started with the
  # first answer), which drops those of a `Hob.Windows` that has ended.

  use GenServer

  @table __MODULE__

  @type answer :: {:ok, [binary()]} | :cancelled

  @doc "Queues an answer for the next dialog of any window of `windows`."
  @spec queue(pid(), answer()) :: :ok
  def queue(windows, answer) do
    keeper = ensure_started()
    :ok = GenServer.call(keeper, {:watch, windows})
    true = :ets.insert(@table, {{windows, System.unique_integer([:monotonic])}, answer})
    :ok
  end

  @doc "The answers that no dialog has taken, the oldest first."
  @spec queued(pid()) :: [answer()]
  def queued(windows), do: Enum.map(entries(windows), &elem(&1, 1))

  @doc "Drops them all."
  @spec clear(pid()) :: :ok
  def clear(windows) do
    for {key, _answer} <- entries(windows), do: :ets.delete(@table, key)
    :ok
  end

  @doc "Takes the oldest answer out. Two windows that ask at once never get the same one."
  @spec take(pid()) :: {:ok, answer()} | :none
  def take(windows) do
    case entries(windows) do
      [] ->
        :none

      [{key, _answer} | _newer] ->
        case :ets.take(@table, key) do
          [{^key, answer}] -> {:ok, answer}
          [] -> take(windows)
        end
    end
  end

  defp entries(windows) do
    if :ets.whereis(@table) == :undefined,
      do: [],
      else: :ets.match_object(@table, {{windows, :_}, :_})
  end

  defp ensure_started do
    case GenServer.start(__MODULE__, [], name: __MODULE__) do
      {:ok, pid} -> pid
      {:error, {:already_started, pid}} -> pid
    end
  end

  @impl GenServer
  def init([]) do
    :ets.new(@table, [:ordered_set, :public, :named_table])
    {:ok, MapSet.new()}
  end

  @impl GenServer
  def handle_call({:watch, windows}, _from, watched) do
    if MapSet.member?(watched, windows) do
      {:reply, :ok, watched}
    else
      Process.monitor(windows)
      {:reply, :ok, MapSet.put(watched, windows)}
    end
  end

  @impl GenServer
  def handle_info({:DOWN, _ref, :process, windows, _reason}, watched) do
    :ets.match_delete(@table, {{windows, :_}, :_})
    {:noreply, MapSet.delete(watched, windows)}
  end
end

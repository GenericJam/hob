defmodule Hob.Inspector.AppTable do
  @moduledoc false
  # What the inspector keeps for an app (a `Hob.Runtime` or a `Hob.Windows`) and any process may read or
  # take without waiting for another: an ETS table with `{app, key}` as its keys. One process owns it,
  # started with the first entry, and drops those of an app that has ended.

  use GenServer

  @type key :: term()

  @doc "Keeps `value` for `app` in `table`, which is also the name of its owner."
  @spec put(atom(), pid(), key(), term()) :: :ok
  def put(table, app, key, value) do
    :ok = table |> ensure_started() |> GenServer.call({:watch, app})
    true = :ets.insert(table, {{app, key}, value})
    :ok
  end

  @doc "What is kept for `app`, in the order of the keys."
  @spec entries(atom(), pid()) :: [{key(), term()}]
  def entries(table, app) do
    if :ets.whereis(table) == :undefined,
      do: [],
      else: for([key, value] <- :ets.match(table, {{app, :"$1"}, :"$2"}), do: {key, value})
  end

  @doc "The one value of `key`, or `nil`."
  @spec get(atom(), pid(), key()) :: term()
  def get(table, app, key) do
    with true <- :ets.whereis(table) != :undefined,
         [{_key, value}] <- :ets.lookup(table, {app, key}) do
      value
    else
      _none -> nil
    end
  end

  @doc "Takes the entry of `key` out. Of several that do so at once, one gets it."
  @spec take(atom(), pid(), key()) :: {:ok, term()} | :none
  def take(table, app, key) do
    case :ets.take(table, {app, key}) do
      [{_key, value}] -> {:ok, value}
      [] -> :none
    end
  end

  defp ensure_started(table) do
    case GenServer.start(__MODULE__, table, name: table) do
      {:ok, pid} -> pid
      {:error, {:already_started, pid}} -> pid
    end
  end

  @impl GenServer
  def init(table) do
    :ets.new(table, [:ordered_set, :public, :named_table, read_concurrency: true])
    {:ok, {table, MapSet.new()}}
  end

  @impl GenServer
  def handle_call({:watch, app}, _from, {table, watched}) do
    if app not in watched, do: Process.monitor(app)
    {:reply, :ok, {table, MapSet.put(watched, app)}}
  end

  @impl GenServer
  def handle_info({:DOWN, _ref, :process, app, _reason}, {table, watched}) do
    :ets.match_delete(table, {{app, :_}, :_})
    {:noreply, {table, MapSet.delete(watched, app)}}
  end
end

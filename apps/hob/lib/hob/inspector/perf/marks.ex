defmodule Hob.Inspector.Perf.Marks do
  @moduledoc false
  # Perf marks (`Hob.Inspector.Perf.mark/3`), each runtime's own.

  alias Hob.Inspector.AppTable

  @doc "Keeps `snapshot` as mark `name` of `runtime`."
  @spec put(GenServer.server(), String.t(), map()) :: :ok
  def put(runtime, name, snapshot) do
    runtime = GenServer.whereis(runtime) || raise ArgumentError, "no runtime #{inspect(runtime)}"
    AppTable.put(__MODULE__, runtime, name, snapshot)
  end

  @doc "Mark `name` of `runtime`, if taken."
  @spec get(GenServer.server(), String.t()) :: map() | nil
  def get(runtime, name) do
    with runtime when is_pid(runtime) <- GenServer.whereis(runtime),
         do: AppTable.get(__MODULE__, runtime, name)
  end
end

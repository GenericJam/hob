defmodule Hob.TestSupport.Gate do
  @moduledoc """
  Holds a process at a point until the test lets it go. Opening a gate before anyone has
  reached it works too, so a test doesn't have to know which comes first.
  """

  use GenServer

  @spec start_link() :: GenServer.on_start()
  def start_link, do: GenServer.start_link(__MODULE__, nil)

  @spec wait(pid(), term()) :: :ok
  def wait(gate, key), do: GenServer.call(gate, {:wait, key}, :infinity)

  @spec open(pid(), term()) :: :ok
  def open(gate, key), do: GenServer.call(gate, {:open, key})

  @doc "Opens the gate for every key, those to come included."
  @spec open_all(pid()) :: :ok
  def open_all(gate), do: GenServer.call(gate, :open_all)

  @impl GenServer
  def init(nil), do: {:ok, %{open: MapSet.new(), all?: false, waiting: []}}

  @impl GenServer
  def handle_call({:wait, key}, from, state) do
    if state.all? or key in state.open,
      do: {:reply, :ok, state},
      else: {:noreply, %{state | waiting: [{key, from} | state.waiting]}}
  end

  def handle_call({:open, key}, _from, state) do
    {:reply, :ok, release(%{state | open: MapSet.put(state.open, key)})}
  end

  def handle_call(:open_all, _from, state), do: {:reply, :ok, release(%{state | all?: true})}

  defp release(state) do
    {released, waiting} =
      Enum.split_with(state.waiting, fn {key, _from} -> state.all? or key in state.open end)

    for {_key, from} <- released, do: GenServer.reply(from, :ok)
    %{state | waiting: waiting}
  end
end

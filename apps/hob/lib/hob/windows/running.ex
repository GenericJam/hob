defmodule Hob.Windows.Running do
  @moduledoc false
  # Which `Hob.Windows` run in this VM, for what is asked without saying which.

  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_opts), do: Registry.child_spec(keys: :duplicate, name: __MODULE__)

  @doc "Enters the calling process, until it ends."
  @spec enter() :: :ok
  def enter do
    # A script can run without the app `:hob` being started.
    if Process.whereis(__MODULE__), do: Registry.register(__MODULE__, :windows, nil)
    :ok
  end

  @doc "The only one that runs. Raises if there is none, or another."
  @spec one!() :: pid()
  def one! do
    running = if Process.whereis(__MODULE__), do: Registry.lookup(__MODULE__, :windows), else: []

    # One that has just ended is forgotten a moment later.
    case for {pid, nil} <- running, Process.alive?(pid), do: pid do
      [pid] ->
        pid

      [] ->
        raise ArgumentError, "no Hob.Windows runs here"

      several ->
        raise ArgumentError,
              "several Hob.Windows run here, so say which: " <>
                Enum.map_join(several, ", ", &shown/1)
    end
  end

  defp shown(pid) do
    case Process.info(pid, :registered_name) do
      {:registered_name, name} when is_atom(name) -> inspect(name)
      _none -> inspect(pid)
    end
  end
end

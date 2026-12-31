defmodule Hob.TestSupport.OwnSettings do
  @moduledoc false

  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc "Stops the `Hob.Settings` hob started, until the test ends, so the test can start its own."
  @spec stop_hobs() :: :ok
  def stop_hobs do
    on_exit(fn -> {:ok, _pid} = Supervisor.restart_child(Hob.Supervisor, Hob.Settings) end)
    :ok = Supervisor.terminate_child(Hob.Supervisor, Hob.Settings)
  end
end

defmodule GPUI.Inspector.Observer do
  @moduledoc false
  # What `GPUI.Inspector.Recorder` and `GPUI.Inspector.Trace` have in common: a process of
  # their own that watches one runtime on behalf of the process that asked for it.

  @doc "Starts `module` with `opts`, the `:runtime`'s pid and the calling process as `:owner`."
  @spec start(module(), GenServer.server(), keyword()) :: {:ok, pid()} | {:error, term()}
  def start(module, runtime, opts) do
    case GenServer.whereis(runtime) do
      pid when is_pid(pid) ->
        GenServer.start(module, Keyword.merge(opts, runtime: pid, owner: self()))

      _ ->
        {:error, "no such runtime: #{inspect(runtime)}"}
    end
  end
end

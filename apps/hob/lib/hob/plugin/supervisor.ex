defmodule Hob.Plugin.Supervisor do
  @moduledoc """
  One plugin's supervisor: calls its `on_start/0`, then starts its `supervised` children.

  `on_start/0` runs in this process, so an ETS table it makes lives as long as the plugin does.

  It is `:temporary`: a plugin that can't start, or whose children keep crashing, stays down until
  the app is started again. The app and the other plugins carry on without it.

  Starting has a time limit, because the app waits for it: without one, a plugin that hangs would
  keep the app from ever opening a window. A process of its own watches the clock, because this one
  and the app's supervisor are both busy with the plugin.
  """

  use Supervisor, restart: :temporary

  alias Hob.Plugin.Manifest

  @doc """
  Starts the plugin described by `manifest`.

  `{:error, {:not_started, timeout}}` is a plugin that was stopped because the time was up.
  """
  @spec start_link(Manifest.t()) :: Supervisor.on_start()
  def start_link(manifest) do
    timeout = Application.get_env(:hob, :plugin_start_timeout, 10_000)
    watch = spawn(fn -> watch(timeout) end)
    result = Supervisor.start_link(__MODULE__, {manifest, watch})

    ref = make_ref()
    send(watch, {:returned, self(), ref})

    receive do
      {^ref, :in_time} -> result
      {^ref, :stopped} -> {:error, {:not_started, timeout}}
    end
  end

  @impl true
  def init({manifest, watch}) do
    send(watch, {:starting, self()})
    if manifest.on_start, do: prepare(manifest.on_start)

    children = Enum.map(manifest.supervised, &{&1, []})
    Supervisor.init(children, strategy: :one_for_one)
  end

  defp prepare(module) do
    case module.on_start() do
      :ok -> :ok
      other -> exit({:on_start, other})
    end
  end

  defp watch(timeout) do
    receive do: ({:starting, plugin} -> watch(plugin, timeout))
  end

  defp watch(plugin, timeout) do
    receive do
      {:returned, caller, ref} -> send(caller, {ref, :in_time})
    after
      timeout ->
        # A supervisor ignores anything milder. Its children are linked to it, and go with it.
        Process.exit(plugin, :kill)
        receive do: ({:returned, caller, ref} -> send(caller, {ref, :stopped}))
    end
  end
end

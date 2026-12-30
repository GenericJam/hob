defmodule Hob.Plugin do
  @moduledoc """
  Finds, starts and lists the plugins an app has activated.

      config :hob, :plugins, [:hob_secure_store]

  Installing a package doesn't activate it: hob reads nothing from a dependency that isn't in
  this list.

  Two things can go wrong, and they are treated differently. A manifest with a problem, or two
  plugins in conflict, is a mistake in the project: the app doesn't start, and the error lists
  every problem at once. A plugin that fails or hangs while it starts (no sound card, no keyring)
  is a fact about this machine: it is logged, `list/0` says why, and the app runs without it.
  "Hangs" is ten seconds, or `config :hob, plugin_start_timeout: milliseconds`.

  A plugin is an ordinary dependency, so its own OTP application starts whether or not it is
  activated. Processes that should wait for activation belong in the manifest's `supervised`.
  """

  require Logger

  alias Hob.Plugin.{Manifest, Packaging}

  @typedoc """
  A plugin as tools and agents see it: plain data that `JSON` can encode.

  `error` is why a `:failed` plugin didn't start. A `:stopped` one did, but its processes have
  since crashed too often, which the log has the reasons for, or been shut down with the app.
  """
  @type entry :: %{
          name: atom(),
          version: String.t(),
          kind: :elixir | :service | :surface,
          description: String.t(),
          nifs: [module()],
          surfaces: [%{name: String.t(), module: module()}],
          selftest: module() | nil,
          status: :running | :failed | :stopped,
          error: String.t() | nil
        }

  @doc """
  Prepares the plugin, once, before its `supervised` children start. The app's start waits for
  it, so keep it short: a plugin that hasn't started after ten seconds is stopped.

  Only for the module a manifest names in `on_start`.
  """
  @callback on_start() :: :ok | {:error, term()}

  @doc """
  Reads the manifests of `apps`, by default the activated plugins, and checks that they fit
  together. Starts nothing and runs none of their code.
  """
  @spec load([atom()]) :: {:ok, [Manifest.t()]} | {:error, Manifest.problems()}
  def load(apps \\ Application.get_env(:hob, :plugins, [])) do
    if is_list(apps) and not List.improper?(apps) and Enum.all?(apps, &is_atom/1) do
      load_all(apps)
    else
      {:error,
       ["config :hob, :plugins must be a list of application names, got #{inspect(apps)}"]}
    end
  end

  @doc false
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg),
    do: %{
      id: __MODULE__,
      start: {__MODULE__, :start_link, []},
      type: :supervisor,
      shutdown: :infinity
    }

  @doc "Starts the activated plugins, in the order of the list."
  @spec start_link() :: Supervisor.on_start() | {:error, {:plugins, Manifest.problems()}}
  def start_link do
    with {:ok, manifests} <- problems_as_reason(load()),
         {:ok, supervisor} <- Supervisor.start_link([], strategy: :one_for_one, name: __MODULE__) do
      # Not what is left of an earlier run, for an on_start/0 that asks.
      :persistent_term.put(__MODULE__, [])
      started = Enum.map(manifests, &{&1, start_plugin(supervisor, &1)})
      :persistent_term.put(__MODULE__, started)
      {:ok, supervisor}
    end
  end

  @doc "The activated plugins and how each is doing now; empty until they have been started."
  @spec list() :: [entry()]
  def list do
    for {manifest, started} <- :persistent_term.get(__MODULE__, []) do
      {status, error} = status(started)

      manifest
      |> Map.take([:name, :kind, :description, :nifs, :surfaces, :selftest])
      |> Map.merge(%{version: version(manifest.name), status: status, error: error})
    end
  end

  defp load_all(apps) do
    names = Enum.uniq(apps)
    read = Enum.map(names, &{&1, Manifest.read(&1)})
    manifests = for {_app, {:ok, manifest}} <- read, do: manifest

    problems =
      for({app, {:error, problems}} <- read, problem <- problems, do: "#{app}: #{problem}") ++
        for(app <- Enum.uniq(apps -- names), do: "#{app}: is activated twice") ++
        conflicts(manifests)

    if problems == [], do: {:ok, manifests}, else: {:error, problems}
  end

  defp conflicts(manifests) do
    packaging =
      case Packaging.merge(manifests) do
        {:ok, _facts} -> []
        {:error, conflicts} -> conflicts
      end

    surfaces(manifests) ++ packaging
  end

  # Modules need no such check: a manifest can only name its own, and no two applications in one
  # release have the same module.
  defp surfaces(manifests) do
    claims =
      for manifest <- manifests, surface <- manifest.surfaces, do: {surface.name, manifest.name}

    for {name, [_, _ | _] = plugins} <- Enum.group_by(claims, &elem(&1, 0), &elem(&1, 1)) do
      "the surface #{inspect(name)} is offered more than once: #{plugins |> Enum.sort() |> Enum.join(", ")}"
    end
  end

  defp problems_as_reason({:error, problems}), do: {:error, {:plugins, problems}}
  defp problems_as_reason(ok), do: ok

  defp start_plugin(supervisor, manifest) do
    child = Supervisor.child_spec({Hob.Plugin.Supervisor, manifest}, id: manifest.name)

    case Supervisor.start_child(supervisor, child) do
      {:ok, pid} ->
        {:ok, pid}

      {:error, {reason, _child}} ->
        error = explain(reason)
        Logger.error("the plugin #{manifest.name} didn't start: #{error}")
        {:error, error}
    end
  end

  defp explain({:on_start, {:error, _reason} = answer}),
    do: "on_start/0 answered #{inspect(answer)}"

  defp explain({:on_start, other}),
    do: "on_start/0 must answer :ok or {:error, reason}, got #{inspect(other)}"

  defp explain({:not_started, timeout}),
    do: "it hadn't started after #{timeout} ms, so hob stopped it"

  defp explain(reason), do: Exception.format_exit(reason)

  # Asks the process and not its supervisor, which can be busy running the on_start/0 that calls
  # this.
  defp status({:error, error}), do: {:failed, error}
  defp status({:ok, pid}), do: {if(Process.alive?(pid), do: :running, else: :stopped), nil}

  defp version(app), do: app |> Application.spec(:vsn) |> to_string()
end

defmodule Hob.Paths do
  @moduledoc """
  The app's own folders for data, config, cache and logs.

  They are where each system wants them, from `:filename.basedir/2`. On Linux that is
  `~/.local/share/my_app` for data and `~/.cache/my_app/log` for logs.

  Under Mix, except with `MIX_ENV=prod`, they are in the project instead: `tmp/dev/my_app/data`,
  `tmp/test/my_app/data` and so on. The author of an app often has it installed too, and code
  that isn't finished must not reach the data in it.

  `HOB_HOME` moves all four, to `$HOB_HOME/my_app/data` and so on, under Mix or not, so a test or
  an agent can run an app away from any other data. The app's name is part of the path because a
  variable reaches every hob app started from the same shell, and two apps must not share a
  database. An empty `HOB_HOME` counts as unset.
  """

  # A release has no Mix.
  @compile {:no_warn_undefined, [Mix, Mix.Project]}

  @type app :: atom() | String.t()
  @type opt :: {:create, boolean()}

  @doc "The folder for the app's data. It is made if missing, unless `create: false`."
  @spec data(app(), [opt()]) :: String.t()
  def data(app, opts \\ []), do: folder(app, :user_data, "data", opts)

  @doc "The folder for config files. It is made if missing, unless `create: false`."
  @spec config(app(), [opt()]) :: String.t()
  def config(app, opts \\ []), do: folder(app, :user_config, "config", opts)

  @doc """
  The folder for files the app can make again. It is made if missing, unless `create: false`.
  """
  @spec cache(app(), [opt()]) :: String.t()
  def cache(app, opts \\ []), do: folder(app, :user_cache, "cache", opts)

  @doc "The folder for log files. It is made if missing, unless `create: false`."
  @spec log(app(), [opt()]) :: String.t()
  def log(app, opts \\ []), do: folder(app, :user_log, "log", opts)

  defp folder(app, basedir, kind, opts) do
    name = name!(app)

    path =
      case home() do
        nil -> basedir |> :filename.basedir(name) |> IO.chardata_to_string()
        home -> Path.join([home, name, kind])
      end

    if Keyword.get(opts, :create, true), do: File.mkdir_p!(path)
    path
  end

  defp home do
    case System.get_env("HOB_HOME", "") do
      "" ->
        if in_development?(), do: Path.expand("../tmp/#{Mix.env()}", Mix.Project.project_file())

      home ->
        Path.expand(home)
    end
  end

  # The module Mix is there wherever Elixir is installed, so ask whether Mix is running. A
  # script with `Mix.install/2` has no project, and no other copy that could be installed.
  defp in_development? do
    List.keymember?(Application.started_applications(), :mix, 0) and Mix.env() != :prod and
      Mix.Project.project_file() != nil
  end

  defp name!(app) when is_atom(app) and app not in [nil, true, false],
    do: app |> Atom.to_string() |> name!()

  defp name!(app) when is_binary(app) do
    if app in ["", ".", ".."] or String.contains?(app, ["/", "\\", "\0"]) do
      raise ArgumentError, "expected an app name that can name a folder, got: #{inspect(app)}"
    end

    app
  end

  defp name!(app) do
    raise ArgumentError, "expected an app name, an atom or a string, got: #{inspect(app)}"
  end
end

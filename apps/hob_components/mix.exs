defmodule Hob.Components.MixProject do
  use Mix.Project

  @version "0.1.0-rc.1"
  @source_url "https://github.com/GenericJam/hob"
  @umbrella_root __DIR__ |> Path.dirname() |> Path.dirname()
  # False when the package is fetched as a dependency (parent directory is not `apps`).
  @in_umbrella Path.basename(Path.dirname(__DIR__)) == "apps" and
                 File.exists?(Path.join(@umbrella_root, "mix.exs"))
  # `hex:` on a sibling makes `mix hex.build` list it as a package requirement, but Hex
  # then reads that sibling's own dependencies from mix.lock, where it has none: a build
  # started in this directory would leave out hob's dependencies. Only the Hex tasks get it.
  @hex_task Enum.any?(System.argv(), &(&1 in ~w(hex.build hex.publish)))

  def project do
    [
      app: :hob_components,
      version: @version,
      build_path: project_path("_build", "_build"),
      config_path: project_path("config/config.exs", "config/config.exs"),
      deps_path: project_path("deps", "deps"),
      lockfile: project_path("mix.lock", "mix.lock"),
      elixir: "~> 1.20",
      elixirc_options: [check_cwd: false],
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      package: package(),
      description: "Declarative conventional controls backed by gpui-component for Hob.",
      source_url: @source_url,
      homepage_url: @source_url,
      docs: docs()
    ]
  end

  def application, do: []

  defp project_path(umbrella_path, package_path) do
    if @in_umbrella, do: Path.join(@umbrella_root, umbrella_path), else: package_path
  end

  defp package do
    [
      name: "hob_components",
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib native mix.exs README.md CHANGELOG.md LICENSE),
      exclude_patterns: [~r{^native/target(?:/|$)}]
    ]
  end

  defp deps do
    [
      hob_dependency(),
      {:ex_doc, "~> 0.40.3", only: :dev, runtime: false}
    ]
  end

  defp hob_dependency do
    case System.get_env("HOB_PACKAGE_VALIDATION_ROOT") do
      nil ->
        if @in_umbrella,
          do: {:hob, "== #{@version}", [in_umbrella: true] ++ hex(:hob)},
          else: {:hob, "== #{@version}"}

      root ->
        {:hob, path: Path.join(root, "hob"), override: true}
    end
  end

  defp hex(app), do: if(@hex_task, do: [hex: app], else: [])

  defp docs do
    [
      main: "Hob.UI",
      source_ref: "v#{@version}",
      # The packages are folders of one repository.
      source_url_pattern: "#{@source_url}/blob/v#{@version}/apps/hob_components/%{path}#L%{line}",
      filter_modules: &documented_module?/2,
      groups_for_modules: [
        Components: [Hob.UI, Hob.UI.Overlay],
        Collections: [
          Hob.UI.Collection,
          Hob.UI.Collection.Source,
          Hob.UI.Collection.Selection
        ]
      ]
    ]
  end

  defp documented_module?(module, _metadata) do
    module in [
      Hob.UI,
      Hob.UI.Overlay,
      Hob.UI.Collection,
      Hob.UI.Collection.Source,
      Hob.UI.Collection.Selection
    ]
  end
end

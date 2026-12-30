defmodule Hob.Maintainer.Release.Version do
  @moduledoc "Typed access to coordinated package release versions."

  @packages [:hob, :hob_components, :hob_native, :hob_dev]

  @spec package_names() :: [atom()]
  def package_names, do: @packages

  @spec fetch!(String.t()) :: Version.t()
  def fetch!(package) when is_binary(package) do
    name =
      Enum.find(@packages, &(Atom.to_string(&1) == package)) ||
        raise ArgumentError, "unknown package: #{package}"

    Mix.Project.in_project(name, Hob.Maintainer.Paths.app(name), fn _project ->
      Mix.Project.config() |> Keyword.fetch!(:version) |> Version.parse!()
    end)
  end

  @spec prerelease?(Version.t()) :: boolean()
  def prerelease?(%Version{pre: pre}), do: pre != []
end

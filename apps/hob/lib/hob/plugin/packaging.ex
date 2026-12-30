defmodule Hob.Plugin.Packaging do
  @moduledoc """
  What the activated plugins need from the packaged app, merged for hob_dev's packagers.

  The result doesn't depend on the order of the plugins: everything is sorted, and two plugins
  that want different values for one key are a conflict, never "the last one wins". Two kinds of
  value do combine: usage descriptions (the text macOS shows when it asks for permission), which
  are joined into one text, and lists.
  """

  alias Hob.Plugin.Manifest

  @type library :: %{plugin: atom(), path: String.t()}

  @typedoc "A library's `path` is relative to its plugin's directory in the release."
  @type t :: %{
          macos: %{info_plist: map(), entitlements: map(), libraries: [library()]},
          windows: %{
            capabilities: [String.t()],
            restricted_capabilities: [String.t()],
            libraries: [library()]
          },
          linux: %{debian_packages: [String.t()], libraries: [library()]}
        }

  @doc "Merges the packaging facts of valid manifests, or lists every conflict between them."
  @spec merge([Manifest.t()]) :: {:ok, t()} | {:error, [String.t(), ...]}
  def merge(manifests) do
    {info_plist, plist_conflicts} = merge_keys(manifests, :info_plist, "the Info.plist key")
    {entitlements, conflicts} = merge_keys(manifests, :entitlements, "the entitlement")

    case plist_conflicts ++ conflicts do
      [] ->
        {:ok,
         %{
           macos: %{
             info_plist: info_plist,
             entitlements: entitlements,
             libraries: libraries(manifests, :macos)
           },
           windows: %{
             capabilities: union(manifests, :windows, :capabilities),
             restricted_capabilities: union(manifests, :windows, :restricted_capabilities),
             libraries: libraries(manifests, :windows)
           },
           linux: %{
             debian_packages: union(manifests, :linux, :debian_packages),
             libraries: libraries(manifests, :linux)
           }
         }}

      conflicts ->
        {:error, conflicts}
    end
  end

  @doc "Whether `key` holds the text macOS shows when it asks for permission. Only Info.plist has them."
  @spec usage_description?(:info_plist | :entitlements, String.t()) :: boolean()
  def usage_description?(field, key),
    do: field == :info_plist and String.ends_with?(key, "UsageDescription")

  defp merge_keys(manifests, field, what) do
    claims =
      for %{name: plugin, packaging: %{macos: %{^field => entries}}} <- manifests,
          {key, value} <- entries,
          do: {key, {plugin, value}}

    {merged, conflicts} =
      claims
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.map(fn {key, claims} -> {key, combine(field, key, claims), claims} end)
      |> Enum.split_with(fn {_key, combined, _claims} -> combined != :conflict end)

    {Map.new(merged, fn {key, {:ok, value}, _claims} -> {key, value} end),
     conflicts |> Enum.map(&conflict(&1, what)) |> Enum.sort()}
  end

  defp combine(field, key, claims) do
    values = claims |> Enum.map(&elem(&1, 1)) |> Enum.uniq() |> Enum.sort()

    cond do
      match?([_same], values) ->
        {:ok, hd(values)}

      Enum.all?(values, &is_list/1) ->
        {:ok, values |> Enum.concat() |> Enum.uniq() |> Enum.sort()}

      usage_description?(field, key) ->
        {:ok, Enum.join(values, " ")}

      true ->
        :conflict
    end
  end

  defp conflict({key, :conflict, claims}, what) do
    wishes =
      claims
      |> Enum.sort()
      |> Enum.map_join(", ", fn {plugin, value} ->
        "#{inspect(plugin)} wants #{inspect(value)}"
      end)

    "plugins disagree about #{what} #{key}: #{wishes}"
  end

  defp union(manifests, system, field) do
    manifests |> Enum.flat_map(& &1.packaging[system][field]) |> Enum.uniq() |> Enum.sort()
  end

  defp libraries(manifests, system) do
    libraries =
      for %{name: plugin, packaging: packaging} <- manifests,
          path <- packaging[system].libraries,
          do: %{plugin: plugin, path: path}

    libraries |> Enum.uniq() |> Enum.sort()
  end
end

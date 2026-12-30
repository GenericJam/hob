defmodule Hob.TestSupport.PluginGenerators do
  @moduledoc """
  Manifests, right and wrong. Keys, texts and paths come from small sets, so that generated
  plugins often want the same thing, or two values for it.
  """

  use ExUnitProperties

  # The size grows with every case. Without a limit, a run of 1,000 cases spends minutes on huge
  # terms.
  @largest_text 60
  @largest_term 12

  @modules [HobSample.NIF, HobSample.SelfTest, HobSample.Server, :hob_sample_nif]

  # Not a ~w list: every character that could close one is in here.
  @pieces ~S"""
  %{ } [ ] { } , => | ( ) . : :: kind: name: nifs: :service :hob_sample HobSample.NIF System.halt()
  " ' \""" ~s( ~q( ~ABC[ #{ \ ; & @ ^ ! + - -> do end fn not when nil true 1 0.5 0x ?a #
  """

  @doc "The modules a generated manifest names; pass them to `Hob.Plugin.Manifest`."
  @spec modules() :: [module()]
  def modules, do: @modules

  @doc "A manifest of the application `app` that is valid, with some optional fields left out."
  @spec manifest(atom()) :: StreamData.t(map())
  def manifest(app) do
    gen all(
          kind <- member_of([:elixir, :service, :surface]),
          nifs <- list_of(member_of(@modules), length: if(kind == :service, do: 1, else: 0)),
          surfaces <- list_of(surface(), length: if(kind == :surface, do: 1, else: 0)),
          description <- text(),
          packaging <- packaging(),
          optional <-
            optional_map(%{
              selftest: member_of(@modules),
              on_start: member_of(@modules),
              supervised: list_of(member_of(@modules), max_length: 2)
            })
        ) do
      Map.merge(optional, %{
        plugin_spec_version: 1,
        name: app,
        kind: kind,
        description: description,
        nifs: nifs,
        surfaces: surfaces,
        packaging: packaging
      })
    end
  end

  @doc "Text made of pieces of manifests and of Elixir code, mostly not valid."
  @spec manifest_text() :: StreamData.t(String.t())
  def manifest_text, do: scale(one_of([any_text(), changed_text()]), &min(&1, @largest_text))

  @doc "Any term, and maps that have a manifest's fields with any term in them."
  @spec manifest_term() :: StreamData.t(term())
  def manifest_term, do: scale(any_manifest_term(), &min(&1, @largest_term))

  defp any_text do
    map({list_of(piece()), member_of(["", " "])}, fn {pieces, space} ->
      Enum.join(pieces, space)
    end)
  end

  # Often still a manifest: a valid one, with a piece or two put in somewhere.
  defp changed_text do
    map({manifest(:hob_sample), float(min: 0.0, max: 1.0), list_of(piece(), max_length: 2)}, fn
      {manifest, place, pieces} ->
        text = inspect(manifest, limit: :infinity, printable_limit: :infinity)
        {before, rest} = String.split_at(text, round(place * String.length(text)))
        before <> Enum.join(pieces) <> rest
    end)
  end

  defp piece do
    known = String.split(@pieces) ++ ["\n", " ", "%{kind: ", "\"text\"", "\e[2J", "\r", "\u202E"]
    one_of([member_of(known), new_name(), string(:printable)])
  end

  defp any_manifest_term do
    odd = [%{}, [1 | 2], ~D[2026-01-01], <<255>>, "", nil, System, %{"a" => [nil]}]
    any = one_of([term(), member_of(odd)])

    fields =
      ~w(plugin_spec_version name kind description selftest nifs surfaces on_start supervised)a

    changed = %{packaging: packaging_term(any)} |> optional_map() |> with_field(fields, any)

    one_of([
      any,
      any_map(member_of(fields), one_of([any, list_of(any)])),
      map({manifest(:hob_sample), changed}, fn {manifest, changed} ->
        Map.merge(manifest, changed)
      end)
    ])
  end

  defp with_field(maps, fields, value) do
    map({maps, member_of(fields), value}, fn {map, field, value} -> Map.put(map, field, value) end)
  end

  defp packaging_term(any) do
    fields = [:info_plist, :entitlements, :libraries, :capabilities, :debian_packages]
    value = one_of([any, any_map(any, any), list_of(any)])
    systems = member_of([:macos, :windows, :linux, :other])
    any_map(systems, one_of([any, any_map(member_of(fields), value)]))
  end

  # map_of/2 gives up when the keys it draws repeat, which few keys and small terms do.
  defp any_map(keys, values), do: map(list_of({keys, values}, max_length: 4), &Map.new/1)

  defp new_name do
    map(
      {member_of(["", ":", "@", "Foo.", "~"]), string(:alphanumeric, min_length: 1),
       member_of(["", ":", "(", "."])},
      fn {before, name, rest} -> before <> name <> rest end
    )
  end

  # The sections and facts two plugins can disagree about are always there.
  defp packaging do
    fixed_map(%{
      macos:
        fixed_map(%{
          info_plist: facts(["NSCameraUsageDescription", "NSMicrophoneUsageDescription"], text()),
          entitlements: facts(["com.apple.security.device.camera", "groups"], plist_value()),
          libraries: paths()
        }),
      windows:
        optional_map(%{
          capabilities: names(),
          restricted_capabilities: names(),
          libraries: paths()
        }),
      linux: optional_map(%{debian_packages: names(), libraries: paths()})
    })
  end

  defp surface do
    fixed_map(%{name: member_of(["plot", "video"]), module: member_of(@modules)})
  end

  defp facts(keys, value), do: any_map(member_of(keys), value)

  defp plist_value do
    frequency([{4, constant(true)}, {1, constant(false)}, {2, names()}, {1, integer(-1..1)}])
  end

  defp names, do: list_of(member_of(["webcam", "libdbus-1-3", "libsecret-1-0"]), max_length: 3)
  defp paths, do: list_of(member_of(["priv/liba.so", "priv/native/b.dll"]), max_length: 2)
  defp text, do: member_of(["To take a picture.", "To scan a code: \"é\"\n#\{x}", "To call."])
end

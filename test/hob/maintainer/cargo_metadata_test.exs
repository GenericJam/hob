defmodule Hob.Maintainer.CargoMetadataTest do
  use ExUnit.Case, async: true

  alias Hob.Maintainer.CargoMetadata
  alias Hob.Maintainer.CargoMetadata.{Dependency, Document, Node, Package, Resolve, Target}

  test "traverses structured resolved dependencies and exposes crate types" do
    graph =
      CargoMetadata.new!(%Document{
        packages: [
          package("nif", "hob_nif", [["cdylib"]]),
          package("core", "hob_core", [["rlib"]]),
          package("component", "hob_components", [["rlib"]]),
          package("upstream", "gpui-component", [["lib"]])
        ],
        resolve: %Resolve{
          nodes: [
            node("nif", ["core", "component"]),
            node("component", ["core", "upstream"]),
            node("core", []),
            node("upstream", [])
          ]
        }
      })

    assert CargoMetadata.depends_on?(graph, "hob_nif", "hob_core")
    assert CargoMetadata.depends_on?(graph, "hob_nif", "hob_components")
    assert CargoMetadata.depends_on?(graph, "hob_nif", "gpui-component")
    refute CargoMetadata.depends_on?(graph, "hob_core", "gpui-component")

    assert CargoMetadata.crate_types(graph, "hob_nif") == [["cdylib"]]
    assert CargoMetadata.crate_types(graph, "hob_core") == [["rlib"]]
    assert CargoMetadata.package_ids(graph, "hob_core") == ["core"]
    assert CargoMetadata.unique_package_id!(graph, "hob_nif") == "nif"
  end

  test "rejects missing and ambiguous package names" do
    graph =
      CargoMetadata.new!(%Document{
        packages: [
          package("one", "duplicate", [["rlib"]]),
          package("two", "duplicate", [["rlib"]])
        ],
        resolve: %Resolve{nodes: [node("one", []), node("two", [])]}
      })

    assert_raise ArgumentError, ~r/ambiguous/, fn ->
      CargoMetadata.unique_package_id!(graph, "duplicate")
    end

    assert_raise ArgumentError, ~r/missing/, fn ->
      CargoMetadata.depends_on?(graph, "missing", "duplicate")
    end
  end

  defp package(id, name, crate_types) do
    %Package{
      id: id,
      name: name,
      version: "0.1.0",
      targets: Enum.map(crate_types, &%Target{crate_types: &1})
    }
  end

  defp node(id, dependencies) do
    %Node{id: id, deps: Enum.map(dependencies, &%Dependency{pkg: &1})}
  end
end

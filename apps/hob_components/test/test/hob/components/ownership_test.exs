defmodule Hob.Components.SchemaIsolationTest do
  use ExUnit.Case, async: true

  alias Hob.Schema.Registry

  test "provider identity follows explicit composition without a global tag manifest" do
    registry =
      Hob.Schema.registry()
      |> Registry.include(Hob.Schema.Surfaces)
      |> Registry.include(Hob.Components.Schema.Declarations)

    assert Registry.provider!(registry, :div) == Hob.Schema.Core
    assert Registry.provider!(registry, :ui_paint) == Hob.Schema.Surfaces
    assert Registry.provider!(registry, :ui_button) == Hob.Components.Schema.Declarations
  end

  test "provider composition has deterministic provider-local order" do
    registry =
      Hob.Schema.registry()
      |> Registry.include(Hob.Schema.Surfaces)
      |> Registry.include(Hob.Components.Schema.Declarations)

    expected =
      Hob.Schema.Core.components() ++
        Hob.Schema.Surfaces.components() ++ Hob.Components.Schema.Declarations.components()

    assert Registry.components(registry) == expected
  end
end

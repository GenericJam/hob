defmodule Hob.Schema.ExtensionTest do
  use ExUnit.Case, async: true

  alias Hob.Schema.Extension

  test "exposes versioned presentation contracts from the canonical component schema" do
    assert [
             %Extension{id: :edge_fade, version: 1},
             %Extension{id: :frost, version: 1},
             %Extension{id: :paint, version: 1}
           ] = Hob.Schema.extensions()

    assert %Extension{
             id: :frost,
             version: 1,
             capabilities: capabilities
           } = Hob.Schema.extension(:frost)

    assert capabilities == [
             :solid_fallback,
             :translucent_fallback,
             :reduced_transparency
           ]

    assert_raise ArgumentError, ~r/unknown Hob extension/, fn ->
      Hob.Schema.extension(:native_widget)
    end
  end
end

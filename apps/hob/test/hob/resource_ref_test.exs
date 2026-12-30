defmodule Hob.ResourceRefTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  test "serializes resource refs in element attrs" do
    ref = Hob.ResourceRef.new("logo", :raster)

    payload =
      ~HOB"""
      <img raster={ref} />
      """
      |> Hob.Element.to_payload()

    assert get_in(payload, [:attrs, :raster]) == %{
             __type__: :resource_ref,
             id: "logo",
             type: :raster
           }
  end

  test "inspects resource refs concisely" do
    assert inspect(Hob.ResourceRef.new("logo", :raster)) == "#Hob.ResourceRef<:raster \"logo\">"
  end
end

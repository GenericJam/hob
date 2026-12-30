defmodule Hob.RasterTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  test "constructs generic raster payloads" do
    raster = Hob.Raster.new(1, 1, <<255, 0, 0, 255>>)

    assert %{
             __type__: :raster,
             width: 1,
             height: 1,
             format: :rgba8,
             data: <<255, 0, 0, 255>>,
             stride: nil
           } = Hob.Raster.to_payload(raster)
  end

  test "validates raster payload shape" do
    assert_raise ArgumentError, ~r/data is too short/, fn ->
      Hob.Raster.new(2, 1, <<255, 0, 0, 255>>)
    end

    assert_raise ArgumentError, ~r/unsupported raster format/, fn ->
      Hob.Raster.new(1, 1, <<255, 0, 0, 255>>, format: :gray8)
    end

    assert %Hob.Raster{stride: 8} =
             Hob.Raster.new(1, 2, <<255, 0, 0, 255, 0, 0, 0, 0, 0, 255, 0, 255>>, stride: 8)
  end

  test "supports <img raster={raster}> in Hob templates" do
    raster = Hob.Raster.new(1, 1, <<255, 0, 0, 255>>)

    assert %Hob.Element{
             type: :img,
             attrs: [raster: ^raster, label: "Preview"],
             children: []
           } =
             ~HOB"""
             <img raster={raster} label="Preview" />
             """
  end

  test "serializes raster attrs for native payloads" do
    raster = Hob.Raster.new(1, 1, <<255, 0, 0, 255>>)

    payload =
      ~HOB"""
      <img raster={raster} />
      """
      |> Hob.Element.to_payload()

    assert %{
             type: :img,
             attrs: %{
               raster: %{
                 __type__: :raster,
                 width: 1,
                 height: 1,
                 format: :rgba8,
                 data: <<255, 0, 0, 255>>
               }
             },
             children: []
           } = payload
  end
end

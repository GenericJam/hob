defmodule Hob.RasterTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  test "one that takes more than the native side makes is refused, with its size" do
    raster = %Hob.Raster{width: 8_193, height: 8_192, data: <<>>}

    assert_raise ArgumentError, ~r/8193x8192 pixels takes 257 MiB; the most is 256 MiB/, fn ->
      Hob.Raster.validate!(raster)
    end
  end

  test "one for a picture may be larger, and nothing else takes it then" do
    data = :binary.copy(<<0>>, 64)
    assert %Hob.Raster{} = raster = Hob.Raster.new(4, 4, data, max_bytes: 64)
    assert raster == Hob.Raster.new(4, 4, data)

    assert_raise ArgumentError, ~r/4x4 pixels takes 1 MiB/, fn ->
      Hob.Raster.new(4, 4, data, max_bytes: 63)
    end

    for bad <- [0, -1, 1.5, nil, :all, [1]] do
      assert_raise ArgumentError, ~r/max_bytes: must be a number/, fn ->
        Hob.Raster.new(4, 4, data, max_bytes: bad)
      end
    end

    large = %Hob.Raster{width: 8_193, height: 8_192, data: <<>>}

    # Large enough now; the pixels are missing.
    assert_raise ArgumentError, ~r/data is too short/, fn ->
      Hob.Raster.validate!(large, max_bytes: 8_193 * 8_192 * 4)
    end

    assert_raise ArgumentError, ~r/the most is 256 MiB/, fn -> Hob.Raster.to_payload(large) end
  end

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

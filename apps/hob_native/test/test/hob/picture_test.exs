defmodule Hob.PictureTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Picture
  alias Hob.Raster

  @moduletag :native

  property "any raster makes a picture of its size" do
    check all width <- integer(1..6),
              height <- integer(1..6),
              padding <- integer(0..5),
              format <- member_of([:rgba8, :bgra8]),
              stride = width * 4 + padding,
              data <- binary(length: stride * height) do
      raster = Raster.new(width, height, data, format: format, stride: stride)
      assert {:ok, %Picture{width: ^width, height: ^height}} = Picture.new(raster)
    end
  end

  property "any bytes make a picture or an error" do
    check all bytes <- binary() do
      assert {:error, :invalid_image} = Picture.decode(bytes)
    end
  end

  test "a picture is made of a file's bytes, no larger than asked" do
    file = bmp(40, 20, {255, 0, 0})
    assert {:ok, %Picture{width: 40, height: 20}} = Picture.decode(file)
    assert {:ok, %Picture{width: 10, height: 5}} = Picture.decode(file, fit: {10, 10})
    assert {:ok, %Picture{width: 40, height: 20}} = Picture.decode(file, fit: {400, 100_000})
    assert_raise ArgumentError, fn -> Picture.decode(file, size: {10, 10}) end
  end

  test "a side no texture can have is refused" do
    assert {:error, :too_large} = Picture.new(Raster.new(16_385, 1, <<0::size(16_385 * 32)>>))
  end

  test "a picture says its size" do
    {:ok, picture} = Picture.new(Raster.new(2, 1, <<0::64>>))
    assert inspect(%{page: picture}) == "%{page: #Hob.Picture<2x1>}"
  end

  defp bmp(width, height, {red, green, blue}) do
    row = :binary.copy(<<blue, green, red>>, width)
    row = row <> <<0::size(rem(4 - rem(width * 3, 4), 4) * 8)>>
    pixels = :binary.copy(row, height)

    <<"BM", 54 + byte_size(pixels)::little-32, 0::32, 54::little-32, 40::little-32,
      width::little-32, height::little-32, 1::little-16, 24::little-16, 0::192>> <> pixels
  end
end

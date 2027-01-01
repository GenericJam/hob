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

  test "pixels that fit the limit, but not with the smaller sizes beside them, are refused" do
    raster = Raster.new(8_192, 8_192, :binary.copy(<<0>>, 8_192 * 8_192 * 4))
    assert {:error, :too_large} = Picture.new(raster)
  end

  test "clear pixels give no colour to their neighbours as a picture is shrunk" do
    row = :binary.copy(<<255, 0, 0, 255, 0, 0, 0, 0>>, 50)
    png = png(100, 100, :binary.copy(<<0, row::binary>>, 100))

    for side <- [50, 33] do
      assert {:ok, %Raster{data: data}} = Hob.Image.decode_thumbnail(png, side, side)

      for <<red, green, blue, alpha <- data>>,
        do: assert({{255, 0, 0}, true} == {{red, green, blue}, alpha in 80..175})
    end
  end

  # The file has no pixels, so nothing but its header can have told the size.
  test "a file with too many pixels is refused by its header" do
    <<header::binary-size(54), _pixels::binary>> = bmp(1, 1, {0, 0, 0})
    <<start::binary-size(18), _size::64, rest::binary>> = header
    file = start <> <<12_000::little-32, 12_000::little-32>> <> rest

    for decode <- [&Picture.decode/1, &Picture.decode(&1, fit: {10, 10}), &Hob.Image.decode/1],
        do: assert({:error, :too_large} = decode.(file))
  end

  test "a box to fit in has two sides, and nil is none" do
    assert {:ok, %Picture{width: 40}} = Picture.decode(bmp(40, 20, {0, 0, 0}), fit: nil)

    for wrong <- [{0, 0}, {-5, 10}, {10, 1.5}, 10],
        do: assert_raise(ArgumentError, ~r/fit:/, fn -> Picture.decode("", fit: wrong) end)
  end

  test "a picture says its size" do
    {:ok, picture} = Picture.new(Raster.new(2, 1, <<0::64>>))
    assert inspect(%{page: picture}) == "%{page: #Hob.Picture<2x1>}"
  end

  # RGBA, 8 bits each.
  defp png(width, height, rows) do
    chunk = fn type, data ->
      <<byte_size(data)::32, type::binary, data::binary, :erlang.crc32(type <> data)::32>>
    end

    <<137, "PNG\r\n", 26, "\n">> <>
      chunk.("IHDR", <<width::32, height::32, 8, 6, 0, 0, 0>>) <>
      chunk.("IDAT", :zlib.compress(rows)) <> chunk.("IEND", "")
  end

  defp bmp(width, height, {red, green, blue}) do
    row = :binary.copy(<<blue, green, red>>, width)
    row = row <> <<0::size(rem(4 - rem(width * 3, 4), 4) * 8)>>
    pixels = :binary.copy(row, height)

    <<"BM", 54 + byte_size(pixels)::little-32, 0::32, 54::little-32, 40::little-32,
      width::little-32, height::little-32, 1::little-16, 24::little-16, 0::192>> <> pixels
  end
end

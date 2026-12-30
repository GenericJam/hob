defmodule GPUI.Inspector.PNGPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.Inspector.PNG

  @signature <<137, 80, 78, 71, 13, 10, 26, 10>>

  property "an encoded image decodes to the same pixels" do
    check all {width, height, pixels} <- image() do
      assert PNG.decode(PNG.encode(pixels, width, height)) ==
               {:ok, %{width: width, height: height, pixels: pixels}}
    end
  end

  property "any bytes decode to an image of the size it says, or give the reason they don't" do
    check all png <- one_of([binary(), damaged(), chunks()]) do
      case PNG.decode(png) do
        {:ok, image} -> assert byte_size(image.pixels) == image.width * image.height * 4
        {:error, reason} -> assert is_binary(reason)
      end

      assert {result, _image_or_reason} = PNG.decode_animation(png)
      assert result in [:ok, :error]
    end
  end

  defp image do
    gen all width <- integer(1..12),
            height <- integer(1..12),
            pixels <- binary(length: width * height * 4) do
      {width, height, pixels}
    end
  end

  # An encoded image cut short, or with some of its bytes replaced.
  defp damaged do
    gen all {width, height, pixels} <- image(),
            png = PNG.encode(pixels, width, height),
            at <- integer(0..(byte_size(png) - 1)),
            bytes <- binary(max_length: 4),
            cut? <- boolean() do
      <<kept::binary-size(^at), rest::binary>> = png
      if cut?, do: kept, else: kept <> bytes <> binary_slice(rest, byte_size(bytes)..-1//1)
    end
  end

  # Well-formed chunks (lengths and CRCs right) of anything, so the damage gets past the
  # checksums: small sizes, every color type and filter, wrong amounts of image data. Each
  # part is mostly right, so that most images have one thing wrong or none.
  defp chunks do
    gen all width <- frequency([{9, integer(1..4)}, {1, constant(0)}]),
            height <- frequency([{9, integer(1..4)}, {1, constant(0)}]),
            depth <- frequency([{9, constant(8)}, {1, member_of([1, 16])}]),
            color <- frequency([{9, member_of([0, 2, 4, 6])}, {1, constant(3)}]),
            count <- frequency([{9, constant(height)}, {1, integer(0..5)}]),
            rows <- list_of(row(width, color), length: count),
            idat <- frequency([{9, constant(:zlib.compress(rows))}, {1, binary()}]),
            extra <- frequency([{3, constant([])}, {1, list_of(extra_chunk(), max_length: 2)}]),
            header = {"IHDR", <<width::32, height::32, depth, color, 0, 0, 0>>},
            chunks <- frequency([{9, constant([header | extra])}, {1, constant(extra)}]) do
      IO.iodata_to_binary([
        @signature,
        Enum.map(chunks ++ [{"IDAT", idat}, {"IEND", ""}], &chunk/1)
      ])
    end
  end

  defp extra_chunk,
    do: {member_of(["tRNS", "acTL", "fcTL", "fdAT", "IDAT"]), binary(max_length: 30)}

  defp row(width, color) do
    channels = Map.get(%{0 => 1, 2 => 3, 4 => 2, 6 => 4}, color, 1)
    map({integer(0..5), binary(length: width * channels)}, fn {filter, row} -> [filter, row] end)
  end

  defp chunk({type, data}),
    do: [<<byte_size(data)::32>>, type, data, <<:erlang.crc32([type, data])::32>>]
end

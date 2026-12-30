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
  # checksums: small sizes, every color type and filter, wrong amounts of image data.
  defp chunks do
    gen all width <- integer(0..4),
            height <- integer(0..4),
            depth <- member_of([8, 8, 8, 16, 1]),
            color <- member_of([0, 2, 4, 6, 3]),
            rows <- list_of(row(width, color), max_length: 5),
            idat <- frequency([{4, constant(:zlib.compress(rows))}, {1, binary()}]),
            extra <-
              list_of(
                {member_of(["tRNS", "acTL", "fcTL", "fdAT", "IDAT"]), binary(max_length: 30)},
                max_length: 2
              ),
            chunks <-
              member_of([
                [{"IHDR", <<width::32, height::32, depth, color, 0, 0, 0>>} | extra],
                extra
              ]) do
      IO.iodata_to_binary([
        @signature,
        Enum.map(chunks ++ [{"IDAT", idat}, {"IEND", ""}], &chunk/1)
      ])
    end
  end

  defp row(width, color) do
    channels = Map.get(%{0 => 1, 2 => 3, 4 => 2, 6 => 4}, color, 1)
    map({integer(0..5), binary(length: width * channels)}, fn {filter, row} -> [filter, row] end)
  end

  defp chunk({type, data}),
    do: [<<byte_size(data)::32>>, type, data, <<:erlang.crc32([type, data])::32>>]
end

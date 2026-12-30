defmodule GPUI.RasterPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.Raster

  property "an accepted raster has bytes for every pixel, and is refused with one byte less" do
    check all width <- integer(-1..6),
              height <- integer(-1..6),
              stride <- one_of([constant(nil), integer(0..40)]),
              data <- binary(max_length: 200) do
      raster = %Raster{width: width, height: height, stride: stride, data: data}

      if accepted?(raster) do
        assert width > 0 and height > 0
        last_pixel = (height - 1) * (stride || width * 4) + (width - 1) * 4
        assert <<_before::binary-size(^last_pixel), _pixel::32, _rest::binary>> = data

        # The last byte any pixel needs.
        exact = %{raster | data: binary_part(data, 0, last_pixel + 4)}
        assert accepted?(exact)
        refute accepted?(%{exact | data: binary_part(data, 0, last_pixel + 3)})
      end
    end
  end

  test "a raster without a size is refused" do
    for {width, height} <- [{0, 1}, {1, 0}, {1, -5}, {nil, 1}] do
      assert_raise ArgumentError, ~r/width and height/, fn ->
        Raster.to_payload(%Raster{width: width, height: height, data: <<0::32>>})
      end
    end
  end

  defp accepted?(raster) do
    %{__type__: :raster} = Raster.to_payload(raster)
    true
  rescue
    ArgumentError -> false
  end
end

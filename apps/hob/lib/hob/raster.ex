defmodule Hob.Raster do
  @moduledoc """
  Generic packed 32-bit CPU raster image payload for Hob image elements.

  This is renderer-independent: image decoders, screenshots, video frames, or
  tensors can produce `%Hob.Raster{}` values. Rows may be tightly packed or
  use an explicit byte stride. The pixels may take 256 MiB at most, but for those that are only for
  `Hob.Picture.new/2` (`:max_bytes`).
  """

  @type format :: :rgba8 | :bgra8

  # The limits of the native side (`image_decode.rs`): for every image it makes pixels of.
  @max_side 16_384
  @max_bytes 256 * 1_024 * 1_024

  @enforce_keys [:width, :height, :data]
  defstruct [:width, :height, :data, format: :rgba8, stride: nil]

  @type t :: %__MODULE__{
          width: pos_integer(),
          height: pos_integer(),
          format: format(),
          data: binary(),
          stride: pos_integer() | nil
        }

  @doc """
  Makes one, or raises. Options: `:format` (`:rgba8`, or `:bgra8`), `:stride`, the bytes from one row to
  the next, and `:max_bytes`, for pixels that `Hob.Picture.new/2` makes a picture of with the same option.
  """
  @spec new(pos_integer(), pos_integer(), binary(), keyword()) :: t()
  def new(width, height, data, opts \\ [])
      when is_integer(width) and width > 0 and is_integer(height) and height > 0 and
             is_binary(data) do
    %__MODULE__{
      width: width,
      height: height,
      data: data,
      format: Keyword.get(opts, :format, :rgba8),
      stride: Keyword.get(opts, :stride)
    }
    |> validate!(Keyword.take(opts, [:max_bytes]))
  end

  @spec validate!(t(), max_bytes: pos_integer()) :: t()
  def validate!(%__MODULE__{} = raster, opts \\ []) do
    unless raster.format in [:rgba8, :bgra8] do
      raise ArgumentError, "unsupported raster format #{inspect(raster.format)}"
    end

    unless positive_integer?(raster.width) and positive_integer?(raster.height) do
      raise ArgumentError, "raster width and height must be positive integers"
    end

    row_bytes = raster.width * 4
    stride = raster.stride || row_bytes

    validate_size!(
      raster,
      row_bytes * raster.height,
      max_bytes!(Keyword.get(opts, :max_bytes, @max_bytes))
    )

    cond do
      not is_integer(stride) or stride < row_bytes ->
        raise ArgumentError, "raster stride must be at least #{row_bytes} bytes"

      byte_size(raster.data) < stride * (raster.height - 1) + row_bytes ->
        raise ArgumentError, "raster data is too short for dimensions and stride"

      true ->
        raster
    end
  end

  defp validate_size!(_raster, bytes, max) when bytes <= max, do: :ok

  defp validate_size!(%{width: width, height: height}, bytes, max) do
    raise ArgumentError,
          size_refused({width, height, bytes, max}) <>
            "; Hob.Picture.decode/2 shrinks a file with :fit"
  end

  @doc false
  # What `:max_bytes` may be: a number of bytes that the native side can take.
  @spec max_bytes!(term()) :: pos_integer()
  def max_bytes!(bytes) when is_integer(bytes) and bytes in 1..0xFFFF_FFFF_FFFF_FFFF//1, do: bytes

  def max_bytes!(other) do
    raise ArgumentError, "max_bytes: must be a number of bytes above 0, got: #{inspect(other)}"
  end

  @doc false
  # Why the native side makes no pixels of an image: its width, height, bytes, and the limit.
  @spec size_refused({pos_integer(), pos_integer(), pos_integer(), pos_integer()}) :: String.t()
  def size_refused({width, height, _bytes, _limit}) when max(width, height) > @max_side,
    do: "an image of #{width}x#{height} pixels; the most is #{@max_side} on a side"

  def size_refused({width, height, bytes, limit}) do
    "an image of #{width}x#{height} pixels takes #{mib(bytes)} MiB; the most is #{mib(limit)} MiB"
  end

  # Rounded up: what is over the limit shouldn't read as the limit.
  defp mib(bytes), do: ceil(bytes / 1_048_576)

  defp positive_integer?(value), do: is_integer(value) and value > 0

  @doc "Converts a validated raster into its renderer-independent payload."
  @spec to_payload(t()) :: map()
  def to_payload(%__MODULE__{} = raster) do
    raster = validate!(raster)

    %{
      __type__: :raster,
      width: raster.width,
      height: raster.height,
      format: raster.format,
      data: raster.data,
      stride: raster.stride
    }
  end
end

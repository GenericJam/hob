defmodule Hob.Image do
  @moduledoc """
  Decodes common encoded image formats into renderer-independent `Hob.Raster` values.

  `decode/1` runs native decoding on a dirty CPU scheduler. File access remains
  explicit through `load/1`, so applications can perform it in their own
  supervised task and report progress or cancellation through normal OTP
  messages.

  Decoding rejects encoded inputs larger than 100 MiB, dimensions above 16,384
  pixels, and images whose pixels take more than 256 MiB, before memory is taken for
  them. The error is `:too_large`. These limits keep malformed or adversarial images from exhausting the native runtime.
  """

  alias Hob.Raster

  @type decode_error :: :invalid_image | :too_large
  @type load_error :: decode_error() | :native_backend_unavailable | File.posix()

  @doc "Decodes PNG, JPEG, WebP, GIF, TIFF, BMP, or ICO image bytes."
  @spec decode(binary()) ::
          {:ok, Raster.t()} | {:error, decode_error() | :native_backend_unavailable}
  def decode(bytes) when is_binary(bytes) do
    case Hob.Native.Backend.decode_image(bytes) do
      {:ok, width, height, rgba} -> {:ok, Raster.new(width, height, rgba)}
      {:error, reason} -> {:error, error(reason)}
    end
  end

  @doc """
  Decodes PNG, JPEG, WebP, GIF, TIFF, BMP, or ICO image bytes, applies the EXIF
  orientation, and shrinks the result to fit within `max_width` x `max_height`
  (never enlarging). Cheaper than `decode/1` for thumbnails of large photos because
  the full-size pixels never cross into the BEAM.
  """
  @spec decode_thumbnail(binary(), pos_integer(), pos_integer()) ::
          {:ok, Raster.t()} | {:error, decode_error() | :native_backend_unavailable}
  def decode_thumbnail(bytes, max_width, max_height)
      when is_binary(bytes) and is_integer(max_width) and max_width > 0 and
             is_integer(max_height) and max_height > 0 do
    case Hob.Native.Backend.decode_image_thumbnail(bytes, max_width, max_height) do
      {:ok, width, height, rgba} -> {:ok, Raster.new(width, height, rgba)}
      {:error, reason} -> {:error, error(reason)}
    end
  end

  defp error("invalid_image"), do: :invalid_image
  defp error({"too_large", _measures}), do: :too_large
  defp error(:native_backend_unavailable = reason), do: reason

  @doc "Reads and decodes an image file. Call from a supervised task when used by UI code."
  @spec load(Path.t()) :: {:ok, Raster.t()} | {:error, load_error()}
  def load(path) when is_binary(path) do
    # Raw, or a file that doesn't answer would stop all file access of the VM (`processes.md`).
    with {:ok, bytes} <- File.read(path, [:raw]), do: decode(bytes)
  end
end

defmodule Hob.Picture do
  @moduledoc """
  A picture for an `img`: a page, a photo, a thumbnail, an icon.

  It is a value like any other. Any process makes one and any window of `Hob.Windows` shows it:

      def mount(%{path: path}, socket) do
        socket = Socket.assign(socket, :page, nil)
        {:ok, Socket.start_async(socket, :page, fn -> load(path) end)}
      end

      def handle_async(:page, {:ok, {:ok, page}}, socket),
        do: {:noreply, Socket.assign(socket, :page, page)}

      defp load(path) do
        with {:ok, bytes} <- File.read(path), do: Hob.Picture.decode(bytes, fit: {1600, 2400})
      end

      # In render/1. An img whose raster is nil draws nothing, and keeps the size of its class.
      <img raster={@page} label="Page 1" class="w-[400px] h-[600px]" />

  Send it, keep it in assigns, in a cache process or in `:persistent_term`; it isn't copied. There
  is nothing to name and nothing to free: a picture goes once no process holds it and no window
  shows it. To replace it, assign another one. A window that shows the old one goes on with it until
  you give it the new one.

  What may surprise you:

    * **Making one takes a while,** 400 ms for a photo of 25 megapixels, and the calling process
      waits. In a window use `Hob.Socket.start_async/4`, as above, and it answers meanwhile. The
      thread that draws never waits for it.
    * **Make it no larger than it is ever shown,** with `:fit`. A picture takes 5 bytes a pixel,
      however small its file is: that photo is 130 MB. The most is 256 MiB, about 50 megapixels, and
      a larger one is `{:error, :too_large}`. With `:fit` only what comes out counts, and the file's own
      pixels may take 256 MiB besides, so give it for every file you didn't make.
    * **A larger one needs `:max_bytes`,** as a scan does: a page of A3 at 600 dpi has 70 megapixels.
      A small file can claim to be huge, so give it for files you know, and for no others.
    * **A large one is a little soft at first.** The graphics card gets it in tiles, a few each
      frame, and only those that are seen. So no window waits for it, but for the first frames after
      it appears, or is moved or zoomed, parts of it are drawn from a smaller size.
      A picture of the window by `Hob.Inspector.screenshot/3` is always sharp.
    * **It can't leave the VM.** Sent to another node, or written to a file and read again, it is
      drawn as a grey box, and the log says so. Send the file's bytes.
    * **A process that dropped a picture** lets go of it at its next garbage collection. A window sees
      to that itself, soon after. Start a cache that is often idle with the option
      `:hibernate_after` of `GenServer.start_link/3`, or it may hold a large one for hours.
    * **One in the arguments of a window** (`Hob.Windows.open/5`) stays as long as the window: they
      are kept to start its process again. Give it a path, or send it the picture.

  `Hob.Raster` is for pixels you compute or change; `new/1` makes a picture of them. For what changes
  many times a second, as a camera, there is `Hob.Stream`.
  """

  alias Hob.Native.Backend
  alias Hob.Raster

  @enforce_keys [:width, :height, :handle]
  defstruct [:width, :height, :handle]

  @typedoc "`width` and `height` are in pixels. `handle` is private."
  @type t :: %__MODULE__{
          width: pos_integer(),
          height: pos_integer(),
          handle: reference()
        }

  # As large as a texture can be.
  @largest 16_384
  # Of the native side (`image_decode.rs`), for every image.
  @max_bytes 256 * 1_024 * 1_024

  @doc """
  Makes a picture of an image file's bytes: PNG, JPEG, WebP, GIF (its first frame), TIFF, BMP or ICO.

  A photo comes out upright, as its file says it was taken (EXIF). `fit: {width, height}` shrinks it
  to fit in that box, in pixels, keeping its shape; it never enlarges. A file may have 100 MiB.

  `max_bytes:` lets a picture take more than 256 MiB, or less. It counts for what comes out, with its
  smaller sizes 5.3 bytes a pixel, and for the file's own pixels on the way. Above 256 MiB the file may
  have as many bytes too. A page of A3 at 600 dpi needs 355 MiB:

      Hob.Picture.decode(scan, max_bytes: 400 * 1024 * 1024)

  In memory it takes a few percent more than that, as it is kept in tiles, and while it is made up to
  three times as much.
  """
  @spec decode(binary(), fit: {pos_integer(), pos_integer()}, max_bytes: pos_integer()) ::
          {:ok, t()} | {:error, :invalid_image | :too_large | :native_backend_unavailable}
  def decode(bytes, opts \\ []) when is_binary(bytes) do
    opts = Keyword.validate!(opts, fit: nil, max_bytes: @max_bytes)
    {width, height} = box!(opts[:fit])
    max = max_bytes!(opts[:max_bytes])
    made(Backend.picture_decode(bytes, min(width, @largest), min(height, @largest), max))
  end

  defp box!(nil), do: {@largest, @largest}

  defp box!({width, height} = box)
       when is_integer(width) and width > 0 and is_integer(height) and height > 0,
       do: box

  defp box!(other) do
    raise ArgumentError,
          "fit: must be {width, height} in whole pixels above 0, or nil, got: #{inspect(other)}"
  end

  defp max_bytes!(bytes) when is_integer(bytes) and bytes in 1..0xFFFF_FFFF_FFFF_FFFF//1,
    do: bytes

  defp max_bytes!(other) do
    raise ArgumentError, "max_bytes: must be a number of bytes above 0, got: #{inspect(other)}"
  end

  @doc """
  Makes a picture of pixels. Neither side may be longer than #{@largest}. `max_bytes:` as for `decode/2`;
  give it to `Hob.Raster.new/4` too, whose pixels may take 256 MiB otherwise.
  """
  @spec new(Raster.t(), max_bytes: pos_integer()) ::
          {:ok, t()} | {:error, :too_large | :native_backend_unavailable}
  def new(%Raster{} = raster, opts \\ []) do
    max = opts |> Keyword.validate!(max_bytes: @max_bytes) |> Keyword.fetch!(:max_bytes)
    max = max_bytes!(max)
    %Raster{width: width, height: height} = Raster.validate!(raster, max_bytes: max)
    format = if raster.format == :bgra8, do: "bgra", else: "rgba"

    made(Backend.picture_new(raster.data, format, width, height, raster.stride || 0, max))
  end

  defp made({:ok, {width, height, handle}}),
    do: {:ok, %__MODULE__{width: width, height: height, handle: handle}}

  defp made({:error, "invalid_image"}), do: {:error, :invalid_image}
  defp made({:error, {"too_large", _measures}}), do: {:error, :too_large}
  defp made({:error, reason}), do: {:error, reason}

  @doc false
  @spec to_payload(t()) :: map()
  def to_payload(%__MODULE__{} = picture),
    do: picture |> Map.from_struct() |> Map.merge(%{__type__: :picture, name: inspect(picture)})

  @doc false
  @spec from_payload(map()) :: t()
  def from_payload(%{__type__: :picture, width: width, height: height, handle: handle}),
    do: %__MODULE__{width: width, height: height, handle: handle}
end

defimpl Inspect, for: Hob.Picture do
  def inspect(%{width: width, height: height}, _opts), do: "#Hob.Picture<#{width}x#{height}>"
end

defmodule Hob.Stream do
  @moduledoc """
  Live video or camera frames, shown in place by every `img` that has the stream's name.

      # In the process that has the camera:
      {:ok, camera} = Hob.Stream.open("camera", format: :nv12, width: 1280, height: 720)

      # For each frame the camera delivers:
      {:ok, _seq} = Hob.Stream.push(camera, nv12_bytes)

      # In any window:
      <img raster={Hob.ResourceRef.new("camera", :raster)} label="Camera" class="w-[640px] h-[360px]" />

  A frame goes from `push/3` straight to the native side: no window renders, and it is decoded
  off the BEAM's schedulers. `open/2` is for the windows of `Hob.Windows`; under `Hob.Runtime` a
  stream is opened with `Hob.Runtime.stream_resource/3`, and is the same from there on.

  Frame formats (`:format`, given when opening the stream or with each push):

    * `:jpeg` (the default) - a JPEG file; its size comes from the file;
    * `:rgba`, `:bgra` - 4 bytes a pixel;
    * `:nv12` - a luma plane, then a half-height plane of interleaved U, V samples;
    * `:yuy2` - 2 bytes a pixel, packed as Y0 U Y1 V for each pair of pixels.

  Raw formats need `:width` and `:height` in pixels (even for `:nv12` and `:yuy2`) and
  take an optional `:stride`, the bytes from one row to the next when rows are padded
  (NV12's chroma plane then starts after `stride * height` bytes). YUV frames are read
  as BT.601 limited (video) range, as cameras deliver them.

  Nothing queues. A push replaces the frame before it if that isn't decoded yet, and a frame is decoded
  only once a window has drawn the one before. So when frames come faster than the screen draws, or
  no window that shows the stream is on the screen, as one that is minimized, the windows skip to the
  latest and the others cost next to nothing (`stats/1` counts them as dropped).
  Frames are shown in the order they were pushed.

  An `img` whose stream has no frame yet draws nothing. While no stream has the name, before one
  opens and after it closes, a window draws a grey box and logs it once. Under `Hob.Runtime` both
  show the installed resource (`Hob.Runtime.put_resource/3`) of the same id, if any, else nothing.
  Sized images scale the frame to fit, as other
  images do, and the display's UI scale applies. Inspector screenshots show the latest
  frame drawn.

  The stream lives until `close/1` or until its owner exits (the process that opened it, or the
  `:owner` pid given as it was opened), and under `Hob.Runtime` until the runtime stops: its
  windows then draw without it and its images are freed. It doesn't belong to a window, and goes on
  when one closes or crashes. Opening a stream with the id of an open one closes the old one.

  So a supervised process that pushes frames (a camera `GenServer`, say) opens its
  stream in `init/1`: when it crashes, its stream closes with it, and the restarted
  process opens a new one with the same id, which every `img` referencing that id shows
  from its first frame, with nothing to change in the views. Its `stats/1` start from
  zero. To keep a stream across restarts of its producer, open it in a process that
  outlives them and pass that pid as `:owner`.

  `stats/1` counts frames; it doesn't time them. For a frame rate, read it twice and
  divide by the time between, measured by the caller:

      {:ok, %{presented: before}} = Hob.Stream.stats(camera)
      started = System.monotonic_time(:millisecond)
      Process.sleep(1_000)
      {:ok, %{presented: now}} = Hob.Stream.stats(camera)
      fps = (now - before) * 1_000 / (System.monotonic_time(:millisecond) - started)

  Displays without streams (`Hob.Test.Display`) answer `{:error, :unsupported}` to
  `Hob.Runtime.stream_resource/3`.
  """

  alias Hob.Stream.Native

  @enforce_keys [:id, :module, :handle]
  defstruct [:id, :module, :handle, frame: %{format: :jpeg, width: 0, height: 0, stride: 0}]

  @type format :: :jpeg | :rgba | :bgra | :nv12 | :yuy2

  @typedoc "A frame's layout: `width`, `height` and `stride` are `0` where not given."
  @type frame :: %{
          format: format(),
          width: non_neg_integer(),
          height: non_neg_integer(),
          stride: non_neg_integer()
        }

  @typedoc """
  What became of a stream's frames: each pushed frame is `presented` (a window drew it),
  `dropped` (a newer one replaced it first), `failed` (it didn't decode; `last_error`
  says why) or still on its way. `decoded` counts frames decoded, `shown` is the
  sequence number of the frame on display and `width` and `height` its size.
  """
  @type stats :: %{
          pushed: non_neg_integer(),
          decoded: non_neg_integer(),
          presented: non_neg_integer(),
          dropped: non_neg_integer(),
          failed: non_neg_integer(),
          shown: pos_integer() | nil,
          width: non_neg_integer(),
          height: non_neg_integer(),
          last_error: atom() | String.t() | nil
        }

  @type t :: %__MODULE__{id: String.t(), module: module(), handle: term(), frame: frame()}

  @doc "Takes a frame (its display's handle, bytes and layout); returns its sequence number."
  @callback push(handle :: term(), data :: binary(), frame()) ::
              {:ok, pos_integer()} | {:error, term()}
  @doc "Closes the stream."
  @callback close(handle :: term()) :: :ok
  @doc "What became of the stream's frames."
  @callback stats(handle :: term()) :: {:ok, stats()} | {:error, term()}
  @doc "Waits until a window has finished drawing frame `seq` or a later one."
  @callback await_presented(handle :: term(), pos_integer(), timeout :: non_neg_integer()) ::
              :ok | {:error, term()}

  @formats [:jpeg, :rgba, :bgra, :nv12, :yuy2]
  @frame_keys [:format, :width, :height, :stride]

  @doc """
  Opens the stream `id` for every window of `Hob.Windows`, now open or later.

  The options are the frames' layout (`:format`, `:width`, `:height`, `:stride`) and `:owner`, the
  process the stream ends with, which is the caller if none is given. It can be opened before the
  first window. With an owner that has ended it is `{:error, :owner_is_dead}`, and a stream that has
  the name goes on. It raises for an `id` that no `img` could ask for: an empty one, or one that isn't
  UTF-8 or has a zero byte.
  """
  @spec open(String.Chars.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def open(id, opts \\ []) do
    {owner, opts} = Keyword.pop(opts, :owner, self())
    id = name!(id)
    is_pid(owner) || raise ArgumentError, "owner: must be a process, got: #{inspect(owner)}"

    with {:ok, frame} <- frame(opts),
         {:ok, handle} <- Native.open(id, owner),
         do: {:ok, %__MODULE__{id: id, module: Native, handle: handle, frame: frame}}
  end

  @doc false
  @spec name!(String.Chars.t()) :: String.t()
  def name!(id) do
    name = to_string(id)

    if name != "" and String.valid?(name) and not String.contains?(name, <<0>>),
      do: name,
      else:
        raise(
          ArgumentError,
          "a stream's name must be UTF-8, not empty and without a zero byte, got: #{inspect(id)}"
        )
  end

  @doc "A resource reference to the stream, for an `img`'s `raster`."
  @spec ref(t()) :: Hob.ResourceRef.t()
  def ref(%__MODULE__{id: id}), do: Hob.ResourceRef.new(id, :raster)

  @doc """
  Pushes a frame: `data` in the stream's format, or in the one `opts` give (`:format`,
  `:width`, `:height`, `:stride`, as for `open/2`). Returns the
  frame's sequence number, increasing with each push, or `{:error, reason}` when the
  frame doesn't match its layout or the stream is closed. The binary is passed to the
  display as is, not copied. A JPEG that doesn't decode is counted in `stats/1`.

  A frame whose pixels would take more than 256 MiB is refused with `{:error, :too_large}`. The
  stream goes on with the next, and the log tells the size of the first.
  """
  @spec push(t(), binary(), keyword()) :: {:ok, pos_integer()} | {:error, term()}
  def push(%__MODULE__{} = stream, data, opts \\ []) when is_binary(data) do
    with {:ok, frame} <- frame(opts, stream.frame) do
      stream.module.push(stream.handle, data, frame)
    end
  end

  @doc "Closes the stream: its windows draw without it and its images are freed."
  @spec close(t()) :: :ok
  def close(%__MODULE__{} = stream), do: stream.module.close(stream.handle)

  @doc "What became of the stream's frames (see `t:stats/0`)."
  @spec stats(t()) :: {:ok, stats()} | {:error, term()}
  def stats(%__MODULE__{} = stream), do: stream.module.stats(stream.handle)

  @doc """
  Waits until a window has finished drawing frame `seq` or a later one: GPUI's draw of it
  (layout and scene) is complete, so the window's layout (`Hob.Runtime.inspect_layout/2`,
  `Hob.Inspector`) and screenshots show it; the system compositor puts it on screen
  after that. `{:error, :timeout}` when none did in `timeout` milliseconds (no window
  shows the stream, say), `{:error, reason}` when frame `seq` failed to decode and no
  later frame is on its way, `{:error, :closed}`.
  """
  @spec await_presented(t(), pos_integer(), non_neg_integer()) :: :ok | {:error, term()}
  def await_presented(%__MODULE__{} = stream, seq, timeout \\ 5_000)
      when is_integer(seq) and seq > 0 and is_integer(timeout) and timeout >= 0,
      do: stream.module.await_presented(stream.handle, seq, timeout)

  @doc false
  # The frame layout `opts` give over `base`, checked.
  @spec frame(keyword(), frame()) :: {:ok, frame()} | {:error, {:invalid_frame, keyword()}}
  def frame(opts, base \\ %{format: :jpeg, width: 0, height: 0, stride: 0}) do
    with true <- Keyword.keyword?(opts),
         [] <- Keyword.drop(opts, @frame_keys),
         frame = Map.merge(base, Map.new(opts)),
         true <- valid_frame?(frame) do
      {:ok, frame}
    else
      _invalid -> {:error, {:invalid_frame, opts}}
    end
  end

  defp valid_frame?(%{format: format, width: width, height: height, stride: stride}) do
    format in @formats and Enum.all?([width, height, stride], &(is_integer(&1) and &1 >= 0)) and
      (format == :jpeg or (width > 0 and height > 0))
  end
end

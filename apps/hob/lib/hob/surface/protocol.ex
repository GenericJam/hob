defmodule Hob.Surface.Protocol do
  @moduledoc """
  The packets `Hob.Surface.Program` and an outside program exchange over the program's
  standard input and output. [Surfaces](surfaces.md) describes them for authors of programs.

  Every packet is `"HBS1"`, a type byte, three zero bytes, the payload's length as 32 bits
  big-endian, and the payload.

  Things that may surprise you:

  - Nothing is searched for in garbage. The first wrong byte ends the conversation, since
    anything after it could be the middle of a picture.
  - A packet is refused on its header, before its payload is kept: when it is longer than its
    type may be, or when it is a frame and the program wasn't told to send one.
    `allow_frame/1` permits one.
  - `decode/2` only cuts the bytes into packets and `read/2` makes sense of one, because the
    first has to keep up with the program and the second needn't (`Hob.Surface.Reader`).
  - Text for the log isn't read here (`log/1`): `Hob.Surface.LogLines` takes any bytes. All
    other text has to be UTF-8.
  """

  alias Hob.Surface.Jpeg

  @magic "HBS1"
  @version 1
  @header_bytes 12
  @frame_header_bytes 16
  @text_bytes 64 * 1024
  @chunk_bytes 64 * 1024
  # The largest side GPUI's stream takes.
  @max_side 16_384

  # From the program.
  @hello 1
  @done 2
  @frame 3
  @describe 4
  @message 5
  @error 6
  @log 7
  @bye 8

  # To the program.
  @to_hello 129
  @to_event 130
  @to_message 131
  @to_sync 132
  @to_ready 133
  @to_close 134

  @type limits :: %{max_frame_bytes: pos_integer(), max_message_bytes: pos_integer()}

  @typedoc "How a frame's bytes are laid out, as the options `Hob.Stream.push/3` takes."
  @type layout :: [
          format: :rgba | :bgra | :jpeg,
          width: pos_integer(),
          height: pos_integer(),
          stride: non_neg_integer()
        ]

  @type packet ::
          {:hello, %{versions: [integer()], label: String.t(), state: String.t()}}
          | {:done, non_neg_integer()}
          | {:frame, binary(), layout()}
          | {:describe, %{optional(:label) => String.t(), optional(:state) => String.t()}}
          | {:message, term(), byte_size :: non_neg_integer()}
          | {:error, String.t()}
          | :bye

  @typedoc "A packet as it came: its type and payload."
  @type raw :: {type :: byte(), payload :: binary()}

  @opaque decoder :: %{
            limits: limits(),
            frame_allowed?: boolean(),
            want: :header | {type :: byte(), length :: non_neg_integer()},
            chunks: [binary()],
            size: non_neg_integer()
          }

  @doc "The protocol's version, the only one there is so far."
  @spec version() :: pos_integer()
  def version, do: @version

  @doc "A decoder for one run of a program. It allows no frame until `allow_frame/1`."
  @spec decoder(limits()) :: decoder()
  def decoder(%{max_frame_bytes: _, max_message_bytes: _} = limits),
    do: %{limits: limits, frame_allowed?: false, want: :header, chunks: [], size: 0}

  @doc "Allows the program one more frame."
  @spec allow_frame(decoder()) :: decoder()
  def allow_frame(decoder), do: %{decoder | frame_allowed?: true}

  @doc """
  Takes bytes in whatever pieces they arrive and returns the packets they complete, or, at
  the first thing that is wrong, why, with the packets before it.
  """
  @spec decode(decoder(), binary()) ::
          {:ok, [raw()], decoder()} | {:error, reason :: term(), [raw()]}
  def decode(decoder, bytes) do
    kept = keep(decoder, bytes)

    case next(kept, []) do
      # The bytes left over are a part of a larger binary, maybe a whole picture, and would
      # keep it in memory until the next packet is complete.
      {:ok, packets, %{size: size} = decoder} when size < kept.size ->
        {:ok, packets, %{decoder | chunks: Enum.map(decoder.chunks, &:binary.copy/1)}}

      waiting_or_error ->
        waiting_or_error
    end
  end

  # Small pieces are joined as they come, or a program that writes a byte at a time would cost
  # many times the memory of what it wrote.
  defp keep(%{chunks: [last | chunks]} = decoder, bytes) when byte_size(last) < @chunk_bytes,
    do: %{decoder | chunks: [last <> bytes | chunks], size: decoder.size + byte_size(bytes)}

  defp keep(decoder, bytes),
    do: %{decoder | chunks: [bytes | decoder.chunks], size: decoder.size + byte_size(bytes)}

  defp next(%{want: :header, size: size} = decoder, packets) when size >= @header_bytes do
    {header, decoder} = take(decoder, @header_bytes)

    case read_header(header, decoder) do
      {:ok, decoder} -> next(decoder, packets)
      {:error, reason} -> {:error, reason, Enum.reverse(packets)}
    end
  end

  defp next(%{want: {type, length}, size: size} = decoder, packets) when size >= length do
    {payload, decoder} = take(decoder, length)
    # For the same reason: a few words from a message may be kept for long.
    payload = if type == @frame, do: payload, else: :binary.copy(payload)
    next(%{decoder | want: :header}, [{type, payload} | packets])
  end

  defp next(decoder, packets), do: {:ok, Enum.reverse(packets), decoder}

  defp take(decoder, count) do
    <<taken::binary-size(^count), rest::binary>> = join(decoder.chunks)
    {taken, %{decoder | chunks: [rest], size: decoder.size - count}}
  end

  defp join([bytes]), do: bytes
  defp join(chunks), do: chunks |> Enum.reverse() |> IO.iodata_to_binary()

  defp read_header(<<@magic, type, 0::24, length::32>>, decoder) do
    max = max_length(type, decoder.limits)

    cond do
      max == nil ->
        {:error, {:unknown_type, type}}

      length > max ->
        {:error, {:too_long, type, length}}

      type == @frame and not decoder.frame_allowed? ->
        {:error, :frame_not_asked_for}

      true ->
        allowed? = decoder.frame_allowed? and type != @frame
        {:ok, %{decoder | want: {type, length}, frame_allowed?: allowed?}}
    end
  end

  defp read_header(_other, _decoder), do: {:error, :not_a_packet}

  defp max_length(@frame, limits), do: @frame_header_bytes + limits.max_frame_bytes
  defp max_length(@message, limits), do: limits.max_message_bytes
  defp max_length(type, _limits) when type in [@hello, @describe, @error, @log], do: @text_bytes
  defp max_length(@done, _limits), do: 4
  defp max_length(@bye, _limits), do: 0
  defp max_length(_type, _limits), do: nil

  @doc "What a packet costs whoever keeps it, in bytes. A frame costs nothing: there is only one."
  @spec cost(raw()) :: non_neg_integer()
  def cost({@frame, _payload}), do: 0
  def cost({_type, payload}), do: max(byte_size(payload), 1024)

  @doc "What a packet for the log says, or `nil` for any other packet."
  @spec log(raw()) :: binary() | nil
  def log({@log, text}), do: text
  def log(_packet), do: nil

  @doc "Makes sense of a packet, or says what is wrong with it."
  @spec read(raw(), limits()) :: {:ok, packet()} | {:error, reason :: term()}
  def read({type, payload}, limits), do: read_payload(type, payload, limits)

  defp read_payload(@done, <<number::32>>, _limits), do: {:ok, {:done, number}}
  defp read_payload(@bye, <<>>, _limits), do: {:ok, :bye}

  defp read_payload(@error, text, _limits),
    do: if(String.valid?(text), do: {:ok, {:error, text}}, else: {:error, :invalid_error})

  defp read_payload(
         @frame,
         <<format, 0::24, width::32, height::32, stride::32, data::binary>>,
         limits
       ) do
    with {:ok, layout} <- layout(format, width, height, stride, data),
         :ok <- check_size(layout, limits),
         do: {:ok, {:frame, data, layout}}
  end

  defp read_payload(@message, json, _limits) do
    with {:ok, message} <- read_json(json), do: {:ok, {:message, message, byte_size(json)}}
  end

  defp read_payload(@hello, json, _limits) do
    with {:ok, %{"versions" => [_ | _] = versions, "label" => label, "state" => state}} <-
           read_json(json),
         true <- text?({:label, label}) and text?({:state, state}),
         true <- Enum.all?(versions, &is_integer/1) do
      {:ok, {:hello, %{versions: versions, label: label, state: state}}}
    else
      _invalid -> {:error, :invalid_hello}
    end
  end

  defp read_payload(@describe, json, _limits) do
    with {:ok, %{} = given} <- read_json(json),
         names = [label: "label", state: "state"],
         texts = for({key, name} <- names, Map.has_key?(given, name), do: {key, given[name]}),
         true <- texts != [] and Enum.all?(texts, &text?/1) do
      {:ok, {:describe, Map.new(texts)}}
    else
      _invalid -> {:error, :invalid_describe}
    end
  end

  defp read_payload(type, _payload, _limits), do: {:error, {:invalid_payload, type}}

  defp text?({:label, label}), do: is_binary(label) and String.trim(label) != ""
  defp text?({:state, state}), do: is_binary(state)

  defp read_json(json) do
    with {:error, _reason} <- JSON.decode(json), do: {:error, :invalid_json}
  end

  # A JPEG says itself how large it is; the sizes beside it aren't believed.
  defp layout(3, _width, _height, 0, data) do
    case Jpeg.size(data) do
      {:ok, {width, height}} -> {:ok, [format: :jpeg, width: width, height: height, stride: 0]}
      :error -> {:error, :invalid_jpeg}
    end
  end

  defp layout(code, width, height, stride, data) when code in [1, 2] do
    row = width * 4
    stride = if stride == 0, do: row, else: stride
    format = if code == 1, do: :rgba, else: :bgra

    if width > 0 and height > 0 and stride >= row and
         byte_size(data) in (stride * (height - 1) + row)..(stride * height)//1,
       do: {:ok, [format: format, width: width, height: height, stride: stride]},
       else: {:error, :invalid_frame}
  end

  defp layout(_code, _width, _height, _stride, _data), do: {:error, :invalid_frame}

  defp check_size(layout, limits) do
    {width, height} = {layout[:width], layout[:height]}

    if max(width, height) <= @max_side and width * height * 4 <= limits.max_frame_bytes,
      do: :ok,
      else: {:error, {:frame_too_large, width, height}}
  end

  @doc "The answer to the program's hello: the version both speak, and the limits."
  @spec hello(limits()) :: iodata()
  def hello(limits), do: packet(@to_hello, JSON.encode!(Map.put(limits, :version, @version)))

  @doc "Something that happened to the region (see `t:Hob.Surface.event/0`)."
  @spec event(Hob.Surface.event()) :: iodata()
  def event({kind, on?}) when kind in [:visible, :focus],
    do: packet(@to_event, JSON.encode!(%{type: kind, on: on?}))

  def event({:theme, theme}), do: packet(@to_event, JSON.encode!(%{type: :theme, theme: theme}))

  def event({kind, %{} = details}),
    do: packet(@to_event, JSON.encode!(Map.put(details, :type, kind)))

  @doc "A message from the app, already encoded as JSON."
  @spec message(json :: binary()) :: iodata()
  def message(json), do: packet(@to_message, json)

  @doc "Asks the program to answer `done` with `number` once it has handled all before this."
  @spec sync(non_neg_integer()) :: iodata()
  def sync(number), do: packet(@to_sync, <<number::32>>)

  @doc "Tells the program it may send a frame."
  @spec ready() :: iodata()
  def ready, do: packet(@to_ready, "")

  @doc "Asks the program to end."
  @spec close() :: iodata()
  def close, do: packet(@to_close, "")

  defp packet(type, payload),
    do: [<<@magic, type, 0::24, IO.iodata_length(payload)::32>>, payload]
end

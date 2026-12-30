defmodule Hob.TestSupport.SurfaceGenerators do
  @moduledoc "What an outside program sends, written out by hand, and events of a surface's region."

  import StreamData

  @types [hello: 1, done: 2, frame: 3, describe: 4, message: 5, error: 6, log: 7, bye: 8]
  @formats [rgba: 1, bgra: 2, jpeg: 3]

  @doc "The bytes of a packet of `type` (a name or a number)."
  @spec packet(atom() | byte(), iodata()) :: binary()
  def packet(type, payload \\ "") do
    type = if is_atom(type), do: Keyword.fetch!(@types, type), else: type
    <<"HBS1", type, 0::24, IO.iodata_length(payload)::32, IO.iodata_to_binary(payload)::binary>>
  end

  @doc "The payload of a frame packet."
  @spec frame(atom(), non_neg_integer(), non_neg_integer(), non_neg_integer(), binary()) ::
          binary()
  def frame(format, width, height, stride, data),
    do: <<@formats[format], 0::24, width::32, height::32, stride::32, data::binary>>

  @doc "A JPEG's header: enough to know its size from, with a segment before it."
  @spec jpeg(1..65_535, 1..65_535, binary()) :: binary()
  def jpeg(width, height, comment \\ "") do
    <<0xFFD8::16, 0xFFFE::16, byte_size(comment) + 2::16, comment::binary, 0xFFC0::16, 11::16, 8,
      height::16, width::16, 1, 1, 0x11, 0, 0xFFDA::16>>
  end

  @doc "A packet's bytes, with what decoding them gives."
  @spec sent_packet() :: StreamData.t({binary(), Hob.Surface.Protocol.packet()})
  def sent_packet do
    one_of([
      map(integer(0..0xFFFFFFFF), &{packet(:done, <<&1::32>>), {:done, &1}}),
      map(string(:utf8), &{packet(:error, &1), {:error, &1}}),
      map(json(), fn value ->
        json = JSON.encode!(value)
        {packet(:message, json), {:message, value, byte_size(json)}}
      end),
      map(string(:utf8), fn text ->
        {packet(:describe, JSON.encode!(%{state: text})), {:describe, %{state: text}}}
      end),
      map({string(:utf8, min_length: 1), string(:utf8)}, fn {label, state} ->
        json = JSON.encode!(%{versions: [1], label: label, state: state})
        {packet(:hello, json), {:hello, %{versions: [1], label: label, state: state}}}
      end),
      constant({packet(:bye), :bye}),
      sent_frame()
    ])
  end

  @doc "A frame packet's bytes, with what decoding them gives."
  @spec sent_frame() :: StreamData.t({binary(), Hob.Surface.Protocol.packet()})
  def sent_frame do
    one_of([
      bind({member_of([:rgba, :bgra]), integer(1..9), integer(1..9), integer(0..3)}, fn
        {format, width, height, padding} ->
          stride = width * 4 + padding

          map(binary(length: stride * (height - 1) + width * 4), fn data ->
            layout = [format: format, width: width, height: height, stride: stride]
            {packet(:frame, frame(format, width, height, stride, data)), {:frame, data, layout}}
          end)
      end),
      map({integer(1..2000), integer(1..2000), binary()}, fn {width, height, comment} ->
        data = jpeg(width, height, comment)
        layout = [format: :jpeg, width: width, height: height, stride: 0]
        {packet(:frame, frame(:jpeg, 0, 0, 0, data)), {:frame, data, layout}}
      end)
    ])
  end

  @doc """
  Anything JSON can carry both ways. Sizes grow with the number of runs, and trees much faster
  than that: at 1,000 runs without a limit they took all the memory there was.
  """
  @spec json() :: StreamData.t(term())
  def json do
    leaf = one_of([integer(), boolean(), constant(nil), string(:utf8), float()])

    leaf
    |> tree(&one_of([list_of(&1), map_of(string(:utf8), &1)]))
    |> scale(&min(&1, 50))
  end

  @doc "Cuts `bytes` in pieces at arbitrary places."
  @spec pieces(binary()) :: StreamData.t([binary()])
  def pieces(bytes) do
    map(list_of(integer(0..byte_size(bytes))), fn cuts ->
      cuts = Enum.sort([0, byte_size(bytes) | cuts])
      Enum.zip_with(cuts, tl(cuts), &binary_part(bytes, &1, &2 - &1))
    end)
  end

  @doc "Something the window tells a surface."
  @spec event() :: StreamData.t(Hob.Surface.event())
  def event do
    at = integer(-50..50)

    one_of([
      map({integer(0..500), integer(0..500), member_of([1.0, 1.5, 2.0])}, fn {w, h, scale} ->
        {:resize, Hob.Surface.geometry(w, h, scale)}
      end),
      map(boolean(), &{:visible, &1}),
      map(member_of([:light, :dark]), &{:theme, &1}),
      map(boolean(), &{:focus, &1}),
      map({member_of([:move, :move, :move, :down, :up]), at, at}, fn {phase, x, y} ->
        Hob.Surface.event!({:pointer, %{phase: phase, x: x, y: y}})
      end),
      map({at, at, member_of([[], [:ctrl]])}, fn {dx, dy, modifiers} ->
        Hob.Surface.event!({:wheel, %{x: 1, y: 1, dx: dx, dy: dy, modifiers: modifiers}})
      end),
      map({member_of([:down, :up]), string(?a..?z, length: 1)}, fn {phase, key} ->
        Hob.Surface.event!({:key, %{phase: phase, key: key}})
      end)
    ])
  end
end

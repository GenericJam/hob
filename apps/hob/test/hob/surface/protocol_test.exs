defmodule Hob.Surface.ProtocolTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.TestSupport.SurfaceGenerators, only: [packet: 1, packet: 2, frame: 5, jpeg: 2]

  alias Hob.Surface.{Jpeg, Protocol}
  alias Hob.TestSupport.SurfaceGenerators, as: Gen

  @limits %{max_frame_bytes: 64 * 1024 * 1024, max_message_bytes: 1024 * 1024}

  defp decoder(limits \\ @limits), do: limits |> Protocol.decoder() |> Protocol.allow_frame()

  # Gives the decoder `pieces` one after another and reads what comes out. `allow` is what
  # happens to the decoder before each piece.
  defp decode_all(pieces, limits \\ @limits, allow \\ & &1) do
    Enum.reduce_while(pieces, {:ok, [], decoder(limits)}, fn piece, {:ok, packets, decoder} ->
      case Protocol.decode(allow.(decoder), piece) do
        {:ok, raw, decoder} -> read_all(raw, limits, packets, {:cont, {:ok, decoder}})
        {:error, reason, raw} -> read_all(raw, limits, packets, {:halt, {:error, reason}})
      end
    end)
  end

  defp read_all([], _limits, packets, {:cont, {:ok, decoder}}),
    do: {:cont, {:ok, packets, decoder}}

  defp read_all([], _limits, packets, {:halt, {:error, reason}}),
    do: {:halt, {:error, reason, packets}}

  defp read_all([raw | rest], limits, packets, then) do
    case Protocol.read(raw, limits) do
      {:ok, packet} -> read_all(rest, limits, packets ++ [packet], then)
      {:error, reason} -> {:halt, {:error, reason, packets}}
    end
  end

  defp refused(bytes, limits \\ @limits) do
    assert {:error, reason, []} = decode_all([bytes], limits)
    reason
  end

  describe "what is refused" do
    test "garbage, at its first twelve bytes" do
      assert {:ok, [], _} = Protocol.decode(decoder(), "<html><bod")
      assert refused("<html><body>") == :not_a_packet
      assert refused(<<"HBS1", 7, 1, 0, 0, 0::32>>) == :not_a_packet
      assert refused(packet(99)) == {:unknown_type, 99}
      assert refused(packet(132, <<0::32>>)) == {:unknown_type, 132}
    end

    test "a packet that says it is too long, before any of it has come" do
      limits = %{@limits | max_message_bytes: 1024}
      assert refused(<<"HBS1", 5, 0::24, 1025::32>>, limits) == {:too_long, 5, 1025}
      assert refused(<<"HBS1", 7, 0::24, 0xFFFFFFFF::32>>) == {:too_long, 7, 0xFFFFFFFF}
      assert refused(<<"HBS1", 3, 0::24, 0xFFFFFFFF::32>>) == {:too_long, 3, 0xFFFFFFFF}
      assert refused(<<"HBS1", 8, 0::24, 1::32>>) == {:too_long, 8, 1}
    end

    test "a frame that wasn't asked for, before any of it has come" do
      header = <<"HBS1", 3, 0::24, 20::32>>

      assert {:error, :frame_not_asked_for, []} =
               Protocol.decode(Protocol.decoder(@limits), header)

      two = :binary.copy(packet(:frame, frame(:rgba, 1, 1, 0, "abcd")), 2)

      assert {:error, :frame_not_asked_for, [{:frame, "abcd", _}]} = decode_all([two])
    end

    test "frames whose size, stride and bytes don't agree" do
      for {width, height, stride, bytes} <- [
            {0, 1, 0, 0},
            {1, 0, 0, 0},
            {2, 2, 0, 15},
            {2, 2, 0, 17},
            {2, 2, 7, 15},
            {2, 2, 10, 17},
            {2, 2, 10, 21},
            {0xFFFFFFFF, 0xFFFFFFFF, 0, 16}
          ] do
        payload = frame(:rgba, width, height, stride, :binary.copy("x", bytes))
        assert refused(packet(:frame, payload)) == :invalid_frame
      end
    end

    test "pictures larger than allowed, a JPEG by the size it claims" do
      limits = %{@limits | max_frame_bytes: 400}
      row = :binary.copy("x", 404)

      assert {:too_long, 3, _} =
               refused(packet(:frame, frame(:rgba, 101, 1, 0, row <> row)), limits)

      assert {:ok, [_], _} =
               decode_all([packet(:frame, frame(:jpeg, 0, 0, 0, jpeg(10, 10)))], limits)

      assert refused(packet(:frame, frame(:jpeg, 1, 1, 0, jpeg(101, 1))), limits) ==
               {:frame_too_large, 101, 1}

      assert refused(packet(:frame, frame(:jpeg, 1, 1, 0, jpeg(65_535, 65_535)))) ==
               {:frame_too_large, 65_535, 65_535}

      # Longer than the native side takes on one side, though small.
      assert refused(packet(:frame, frame(:jpeg, 1, 1, 0, jpeg(16_385, 1)))) ==
               {:frame_too_large, 16_385, 1}
    end

    test "JPEGs without a readable size" do
      for data <- [
            "",
            "GIF89a",
            <<0xFFD8::16>>,
            <<0xFFD8::16, 0xFFDA::16, 0::64>>,
            jpeg(1, 1) |> binary_part(0, 12)
          ] do
        assert refused(packet(:frame, frame(:jpeg, 1, 1, 0, data))) == :invalid_jpeg
      end
    end

    test "JSON that doesn't say what it should" do
      assert refused(packet(:message, "{")) == :invalid_json
      assert refused(packet(:message, "\"\xFF\"")) == :invalid_json
      assert refused(packet(:hello, "[]")) == :invalid_hello
      assert refused(packet(:hello, ~s({"versions":[],"label":"a","state":""}))) == :invalid_hello

      assert refused(packet(:hello, ~s({"versions":["1"],"label":"a","state":""}))) ==
               :invalid_hello

      assert refused(packet(:hello, ~s({"versions":[1],"label":"","state":""}))) == :invalid_hello
      assert refused(packet(:describe, ~s({"label":""}))) == :invalid_describe
      assert refused(packet(:describe, ~s({"state":7}))) == :invalid_describe
      assert refused(packet(:describe, "{}")) == :invalid_describe
      assert refused(packet(:describe, ~s({"label":false,"state":"a"}))) == :invalid_describe
      assert refused(packet(:describe, ~s({"label":" ","state":"a"}))) == :invalid_describe

      assert refused(packet(:hello, ~s({"versions":[1],"label":" ","state":""}))) ==
               :invalid_hello

      assert refused(packet(:error, "\xFF")) == :invalid_error
    end
  end

  test "the size of a real JPEG, with its tables before the frame header" do
    # 3 x 2 pixels, from Pillow, cut off after the frame header.
    jpeg =
      Base.decode16!(
        "FFD8FFE000104A46494600010100000100010000FFFE0003AAFFC2000B080002000301011100FFDA"
      )

    assert Jpeg.size(jpeg) == {:ok, {3, 2}}
  end

  test "bytes that come one at a time take about the memory of the bytes" do
    header = <<"HBS1", 3, 0::24, 1_000_016::32>>
    {:ok, [], decoder} = Protocol.decode(decoder(), header)

    decoder =
      Enum.reduce(1..200_000, decoder, fn _, decoder ->
        {:ok, [], decoder} = Protocol.decode(decoder, "x")
        decoder
      end)

    assert Enum.count_until(decoder.chunks, 10) < 10
  end

  test "what is kept of small packets and of the next one doesn't keep a picture in memory" do
    picture = packet(:frame, frame(:rgba, 1000, 1000, 0, :binary.copy("abcd", 1_000_000)))
    text = String.duplicate("e", 100)
    next = binary_part(packet(:error, String.duplicate("n", 200)), 0, 100)
    bytes = picture <> packet(:error, text) <> next

    # In one piece, and in two that have to be joined.
    for at <- [byte_size(bytes), 100_000] do
      <<first::binary-size(^at), second::binary>> = bytes
      assert {:ok, packets, decoder} = decode_all([first, second])
      assert {:error, ^text} = List.last(packets)

      assert text
             |> then(fn _ -> elem(List.last(packets), 1) end)
             |> :binary.referenced_byte_size() == 100

      assert decoder.chunks |> Enum.map(&:binary.referenced_byte_size/1) |> Enum.sum() < 1_000
    end
  end

  property "every packet sent is received, wherever the bytes are cut" do
    check all(
            sent <- list_of(Gen.sent_packet(), max_length: 5),
            # One frame to a piece, as the decoder is told between them.
            pieces <- fixed_list(for {bytes, _packet} <- sent, do: Gen.pieces(bytes))
          ) do
      assert {:ok, received, _decoder} =
               pieces |> Enum.concat() |> decode_all(@limits, &Protocol.allow_frame/1)

      assert received === Enum.map(sent, &elem(&1, 1))
    end
  end

  property "any bytes after a good packet give packets or an error, the same however they are cut" do
    check all(
            {good, _packet} <- Gen.sent_packet(),
            garbage <-
              one_of([
                binary(),
                map({integer(0..9), binary()}, fn {type, payload} -> packet(type, payload) end)
              ]),
            pieces <- Gen.pieces(good <> garbage)
          ) do
      case decode_all([good <> garbage]) do
        {:ok, packets, _decoder} -> assert {:ok, ^packets, _} = decode_all(pieces)
        error -> assert error === decode_all(pieces)
      end
    end
  end

  property "a packet with some bytes changed is a packet or an error" do
    check all(
            {bytes, _packet} <- Gen.sent_packet(),
            at <- integer(0..(byte_size(bytes) - 1)),
            byte <- integer(0..255)
          ) do
      <<before::binary-size(^at), _old, rest::binary>> = bytes

      case decode_all([<<before::binary, byte, rest::binary>>]) do
        {:ok, packets, _decoder} -> assert length(packets) <= 1 + div(byte_size(bytes), 12)
        {:error, _reason, packets} -> assert length(packets) <= div(byte_size(bytes), 12)
      end
    end
  end

  property "a JPEG's size is what its header says, whatever comes before it" do
    check all(
            width <- integer(1..65_535),
            height <- integer(1..65_535),
            segments <- list_of({member_of([0xE0, 0xDB, 0xC4, 0xC8, 0xCC, 0xFE]), binary()}),
            fill <- integer(0..3),
            header <- member_of([0xC0, 0xC1, 0xC2, 0xC9, 0xCF])
          ) do
      before =
        for {marker, data} <- segments, into: <<>> do
          <<0xFF, marker, byte_size(data) + 2::16, data::binary>>
        end

      jpeg =
        <<0xFFD8::16, before::binary, :binary.copy(<<0xFF>>, fill)::binary, 0xFF, header, 11::16,
          8, height::16, width::16, 1, 1, 0x11, 0>>

      assert Jpeg.size(jpeg) == {:ok, {width, height}}
    end
  end

  property "any bytes have a JPEG's size or none" do
    check all(bytes <- binary(), start <- member_of(["", <<0xFFD8::16>>, <<0xFFD8::16, 0xFF>>])) do
      assert Jpeg.size(start <> bytes) == :error or
               match?({:ok, {_, _}}, Jpeg.size(start <> bytes))
    end
  end
end

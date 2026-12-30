defmodule Hob.Surface.Jpeg do
  @moduledoc """
  Reads a JPEG's size from its header, without decoding it.

  A JPEG of a few hundred bytes can claim to be 65,535 pixels square, and whoever decodes it
  then allocates 16 GB. The size has to be known before the picture is passed on.
  """

  # The markers that start a frame header: C0 to CF, but for the tables C4 and CC and the
  # reserved C8.
  @frame_headers [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7] ++
                   [0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]

  @doc "The width and height a JPEG file claims, or `:error` when it has no readable header."
  @spec size(binary()) :: {:ok, {pos_integer(), pos_integer()}} | :error
  def size(<<0xFF, 0xD8, segments::binary>>), do: scan(segments)
  def size(data) when is_binary(data), do: :error

  defp scan(<<0xFF, 0xFF, rest::binary>>), do: scan(<<0xFF, rest::binary>>)

  defp scan(<<0xFF, marker, _length::16, _precision, height::16, width::16, _rest::binary>>)
       when marker in @frame_headers and height > 0 and width > 0,
       do: {:ok, {width, height}}

  # DA starts the picture itself: a frame header had to come before it.
  defp scan(<<0xFF, marker, length::16, rest::binary>>)
       when marker not in @frame_headers and marker not in [0xD9, 0xDA] and length >= 2 do
    case rest do
      <<_segment::binary-size(^length - 2), rest::binary>> -> scan(rest)
      _cut_off -> :error
    end
  end

  defp scan(_other), do: :error
end

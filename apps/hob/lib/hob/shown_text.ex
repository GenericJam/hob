defmodule Hob.ShownText do
  @moduledoc """
  Makes of any bytes a text that can be drawn and read aloud. The name or the contents of a file
  can have anything in them.
  """

  @doc """
  `text` with `\\uFFFD` for what isn't UTF-8, and for each zero byte: D-Bus carries none, and on Linux
  one ended accessibility for the whole app. A zero byte and `\\uFFFD` are both one UTF-16 unit, so
  places counted in the text stay right.
  """
  @spec new(binary()) :: String.t()
  def new(text) when is_binary(text) do
    text = if String.valid?(text), do: text, else: String.replace_invalid(text)
    String.replace(text, <<0>>, "\uFFFD")
  end

  @doc "Whether `text` is shown as it is."
  @spec plain?(binary()) :: boolean()
  def plain?(text) when is_binary(text),
    do: String.valid?(text) and not String.contains?(text, <<0>>)
end

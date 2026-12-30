defmodule Hob.Surface.LogLines do
  @moduledoc """
  Turns what a program writes to its standard error into lines, and no more of them than a
  log can take.

  A program may write 256 lines at once and 64 a second after that, of 1 KB each; longer ones
  count as more. The rest is left out, mostly unread, so a program that writes without end
  costs next to nothing, and a line says how much is missing. Lines longer than 4 KB are cut
  into pieces.
  """

  @burst_lines 256
  @lines_a_second 64
  @line_cost 1024
  @max_line 4 * 1024

  @type t :: %{
          allowance: float(),
          at: integer() | nil,
          rest: binary(),
          left_out: non_neg_integer()
        }

  @doc "Nothing written yet."
  @spec new() :: t()
  def new, do: %{allowance: burst(), at: nil, rest: "", left_out: 0}

  @doc "Takes bytes that arrived at `now` (milliseconds) and returns the lines they complete."
  @spec push(t(), binary(), integer()) :: {[String.t()], t()}
  def push(log, bytes, now) do
    earned = (now - (log.at || now)) * @lines_a_second * @line_cost / 1_000
    log = %{log | allowance: min(log.allowance + earned, burst()), at: now}

    if log.allowance > 0 do
      missing_before = missing(log)
      {lines, rest} = split(log.rest <> bytes)
      {lines, more} = Enum.split(lines, ceil(log.allowance / @line_cost))
      cost = Enum.sum_by(lines, &max(byte_size(&1), @line_cost))
      left_out = Enum.sum_by(more, &(byte_size(&1) + 1))
      log = %{log | allowance: log.allowance - cost, rest: rest, left_out: left_out}
      {missing_before ++ Enum.map(lines, &clean/1), log}
    else
      {[], leave_out(log, byte_size(bytes))}
    end
  end

  @doc "Counts bytes that were left out before they got here."
  @spec leave_out(t(), non_neg_integer()) :: t()
  def leave_out(log, bytes), do: %{log | left_out: log.left_out + bytes}

  defp burst, do: @burst_lines * @line_cost / 1

  @doc "The line not yet ended, when the program has."
  @spec flush(t()) :: {[String.t()], t()}
  def flush(log) do
    lines = if log.rest == "", do: [], else: [clean(log.rest)]
    {lines ++ missing(log), %{log | rest: "", left_out: 0}}
  end

  @doc """
  `text` with its control characters but tabs written out, as `\\x1B`. A program's words may
  hold data from anywhere, and with them it could forge log entries or command a terminal.
  """
  @spec escape(binary()) :: String.t()
  def escape(text) do
    text
    |> String.replace_invalid()
    |> String.replace(~r/[\x00-\x08\x0A-\x1F\x7F-\x{9F}]/u, fn <<code::utf8>> ->
      "\\x" <> Base.encode16(<<code>>)
    end)
  end

  defp missing(%{left_out: 0}), do: []
  defp missing(%{left_out: bytes}), do: ["(#{bytes} bytes left out here)"]

  defp split(bytes) do
    {ended, [rest]} = bytes |> :binary.split("\n", [:global]) |> Enum.split(-1)
    {pieces, rest} = cut(rest, [])
    {ended |> Enum.flat_map(&whole/1) |> Kernel.++(pieces), rest}
  end

  defp whole(line) do
    {pieces, rest} = cut(line, [])
    pieces ++ [rest]
  end

  defp cut(<<piece::binary-size(@max_line), rest::binary>>, pieces) when rest != "",
    do: cut(rest, [piece | pieces])

  defp cut(rest, pieces), do: {Enum.reverse(pieces), rest}

  defp clean(line), do: line |> String.trim_trailing("\r") |> escape()
end

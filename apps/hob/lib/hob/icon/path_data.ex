defmodule Hob.Icon.PathData do
  @moduledoc "Checks the `d` of an SVG path, of which a renderer would draw only what stands before a mistake."

  @arguments %{?m => 2, ?l => 2, ?h => 1, ?v => 1, ?c => 6, ?s => 4, ?q => 4, ?t => 2, ?a => 7}
  @number ~r/\A[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d{1,2})?/

  @doc "Whether `data` is a path from its start to its end."
  @spec valid?(String.t()) :: boolean()
  def valid?(data) do
    case skip(data) do
      <<first, _rest::binary>> = data when first in ~c"Mm" -> commands(data)
      _no_move -> false
    end
  end

  defp commands(""), do: true
  defp commands(<<close, rest::binary>>) when close in ~c"Zz", do: rest |> skip() |> commands()

  defp commands(<<command, rest::binary>>) do
    command = if command in ?A..?Z, do: command + 32, else: command
    kind = if command == ?a, do: :arc, else: :numbers

    case @arguments do
      %{^command => count} -> rest |> skip() |> arguments(kind, count)
      _no_command -> false
    end
  end

  # Once, and then as often as there are more numbers.
  defp arguments(data, kind, count) do
    case group(data, kind, count) do
      {:ok, <<next, _rest::binary>> = rest} when next in ~c"+-.,0123456789" ->
        rest |> comma() |> arguments(kind, count)

      {:ok, rest} ->
        commands(rest)

      :error ->
        false
    end
  end

  defp group(rest, _kind, 0), do: {:ok, rest}

  # The two flags of an arc are one digit each, and need nothing between them.
  defp group(<<flag, rest::binary>>, :arc, left) when left in [3, 4] and flag in ~c"01",
    do: rest |> between(left) |> group(:arc, left - 1)

  defp group(_no_flag, :arc, left) when left in [3, 4], do: :error

  defp group(data, kind, left) do
    case Regex.run(@number, data) do
      [number] ->
        data
        |> binary_part(byte_size(number), byte_size(data) - byte_size(number))
        |> between(left)
        |> group(kind, left - 1)

      nil ->
        :error
    end
  end

  # A comma stands between two numbers, and not after the last one.
  defp between(rest, 1), do: skip(rest)
  defp between(rest, _left), do: rest |> skip() |> comma()

  defp comma("," <> rest), do: skip(rest)
  defp comma(rest), do: rest

  defp skip(<<space, rest::binary>>) when space in ~c" \t\n\r\f", do: skip(rest)
  defp skip(rest), do: rest
end

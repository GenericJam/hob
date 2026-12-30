defmodule Hob.Maintainer.Notices.License do
  @moduledoc """
  Which licence a package is used under, and which of its licence texts say so.

  An SPDX expression is read into a tree: `(MIT OR Apache-2.0) AND Unicode-3.0` is
  `{:and, {:or, "MIT", "Apache-2.0"}, "Unicode-3.0"}`.
  """

  @type tree :: String.t() | {:and, tree(), tree()} | {:or, tree(), tree()}

  # The licences hob accepts, the preferred first, each with words only its text has. MIT
  # comes first because hob itself is MIT and it asks the least.
  @allowed [
    # Unicode-3.0 starts with the same words, but for a copy "of data files".
    {"MIT",
     "Permission is hereby granted, free of charge, to any person obtaining a copy of this software"},
    {"Apache-2.0", "Apache License Version 2.0, January 2004"},
    {"Apache-2.0 WITH LLVM-exception", "LLVM Exceptions to the Apache 2.0 License"},
    {"BSD-2-Clause", "Redistribution and use in source and binary forms"},
    # Has the words of BSD-2-Clause too; `text_of?/2` tells them apart.
    {"BSD-3-Clause", "endorse or promote products derived from this software without specific"},
    {"ISC",
     "provided that the above copyright notice and this permission notice appear in all copies"},
    {"Zlib", "freely, subject to the following restrictions"},
    # ISC goes on with a condition here.
    {"0BSD", "with or without fee is hereby granted. THE SOFTWARE IS PROVIDED"},
    {"CC0-1.0", "CC0 1.0 Universal"},
    {"Unlicense", "This is free and unencumbered software released into the public domain"},
    {"Unicode-3.0", "UNICODE LICENSE V3"},
    {"BSL-1.0", "Boost Software License - Version 1.0"},
    # Zlib's third point is another one.
    {"bzip2-1.0.6", "as being the original software. 4. The name of the author may not be used"},
    {"MPL-2.0", "Mozilla Public License Version 2.0"}
  ]
  @ids Enum.map(@allowed, &elem(&1, 0))
  @words Map.new(@allowed)

  @doc "The accepted licences, the preferred first."
  @spec allowed() :: [String.t()]
  def allowed, do: @ids

  @doc """
  Picks the preferred accepted licences of `expression` that `texts` has the words of, and
  returns them with the texts to print: all but those of the licences not taken.

  Apache-2.0's text is the same for everyone, so `apache` stands in where a package has
  none. The other licences name their copyright holder, and a missing text is an error.
  """
  @spec choose(String.t() | nil, [String.t()], String.t()) ::
          {:ok, [String.t()], [String.t()]} | {:error, String.t()}
  def choose(expression, texts, apache) do
    with {:ok, tree} <- parse(expression || "") do
      there = Enum.filter(@ids, fn id -> Enum.any?(texts, &text_of?(id, &1)) end)

      cond do
        used = best(tree, there) ->
          {:ok, used, printed(texts, tree, used)}

        used = best(tree, ["Apache-2.0" | there]) ->
          {:ok, used, [apache | printed(texts, tree, used)]}

        best(tree, @ids) ->
          {:error, "no text for #{expression}"}

        true ->
          {:error, "#{expression} is not an accepted licence"}
      end
    end
  end

  @doc "Whether a text is one of the GNU licences (MPL-2.0 only mentions them)."
  @spec gnu?(String.t()) :: boolean()
  def gnu?(text), do: squeeze(text) =~ ~r/GNU (?:LESSER |LIBRARY |AFFERO )?GENERAL PUBLIC LICENSE/

  @doc "A text with every run of white space as one space, to compare texts by."
  @spec squeeze(String.t()) :: String.t()
  def squeeze(text), do: text |> String.split() |> Enum.join(" ")

  @doc "Reads an SPDX expression, with `/` for `OR` as old crates write it."
  @spec parse(String.t()) :: {:ok, tree()} | {:error, String.t()}
  def parse(expression) do
    tokens =
      expression
      |> String.replace("/", " OR ")
      |> String.replace(["(", ")"], &" #{&1} ")
      |> String.split()

    case any(tokens) do
      {tree, []} -> {:ok, tree}
      _incomplete -> {:error, "#{inspect(expression)} is not a licence expression"}
    end
  end

  defp any(tokens) do
    with {left, ["OR" | rest]} <- all(tokens),
         {right, rest} <- any(rest),
         do: {{:or, left, right}, rest}
  end

  defp all(tokens) do
    with {left, ["AND" | rest]} <- one(tokens),
         {right, rest} <- all(rest),
         do: {{:and, left, right}, rest}
  end

  defp one(["(" | rest]) do
    case any(rest) do
      {inner, [")" | rest]} -> {inner, rest}
      _unclosed -> :error
    end
  end

  defp one([word | _rest]) when word in ~w[OR AND WITH )], do: :error
  defp one([id, "WITH", exception | rest]), do: {"#{id} WITH #{exception}", rest}
  defp one([id | rest]), do: {id, rest}
  defp one([]), do: :error

  # The licences to follow when only `usable` ones can be: all sides of an AND, and of an OR the
  # side whose least preferred licence is the most preferred. Nil if there is no way.
  defp best({:and, left, right}, usable) do
    with [_id | _ids] = left <- best(left, usable),
         [_id | _ids] = right <- best(right, usable),
         do: Enum.sort_by(Enum.uniq(left ++ right), &rank/1)
  end

  defp best({:or, left, right}, usable) do
    [best(left, usable), best(right, usable)]
    |> Enum.reject(&is_nil/1)
    |> Enum.min_by(fn ids -> ids |> Enum.map(&rank/1) |> Enum.reverse() end, fn -> nil end)
  end

  defp best(id, usable), do: if(id in usable, do: [id])

  defp rank(id), do: Enum.find_index(@ids, &(&1 == id))

  defp printed(texts, tree, used) do
    not_used = tree |> ids() |> Enum.uniq() |> Enum.reject(&(&1 in used))

    Enum.reject(texts, fn text ->
      Enum.any?(not_used, &text_of?(&1, text)) and not Enum.any?(used, &text_of?(&1, text))
    end)
  end

  defp ids({_and_or, left, right}), do: Enum.flat_map([left, right], &ids/1)
  defp ids(id), do: [id]

  defp text_of?("BSD-2-Clause", text),
    do: has_words?("BSD-2-Clause", text) and not has_words?("BSD-3-Clause", text)

  defp text_of?(id, text) when is_map_key(@words, id), do: has_words?(id, text)
  defp text_of?(id, text), do: id =~ ~r/^[AL]?GPL-/ and gnu?(text)

  defp has_words?(id, text), do: text |> squeeze() |> String.contains?(@words[id])
end

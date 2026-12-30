defmodule Hob.Maintainer.Notices.License do
  @moduledoc """
  Which licence a package is used under, and which of its licence texts say so.

  An SPDX expression is read as alternatives, each a list of licences that all apply:
  `(MIT OR Apache-2.0) AND Unicode-3.0` is `[["MIT", "Unicode-3.0"], ["Apache-2.0", "Unicode-3.0"]]`.
  """

  # The licences hob accepts, the preferred first, each with words only its text has. MIT
  # comes first because hob itself is MIT and it asks the least.
  @allowed [
    # Unicode-3.0 starts with the same words, but for a copy "of data files".
    {"MIT",
     "Permission is hereby granted, free of charge, to any person obtaining a copy of this software"},
    {"Apache-2.0", "Apache License Version 2.0, January 2004"},
    {"Apache-2.0 WITH LLVM-exception", "LLVM Exceptions to the Apache 2.0 License"},
    {"BSD-2-Clause", "Redistribution and use in source and binary forms"},
    {"BSD-3-Clause", "Redistribution and use in source and binary forms"},
    {"ISC",
     "provided that the above copyright notice and this permission notice appear in all copies"},
    {"Zlib", "freely, subject to the following restrictions"},
    {"0BSD", "for any purpose with or without fee is hereby granted"},
    {"CC0-1.0", "CC0 1.0 Universal"},
    {"Unlicense", "This is free and unencumbered software released into the public domain"},
    {"Unicode-3.0", "UNICODE LICENSE V3"},
    {"BSL-1.0", "Boost Software License - Version 1.0"},
    {"bzip2-1.0.6", "The origin of this software must not be misrepresented"},
    {"MPL-2.0", "Mozilla Public License Version 2.0"}
  ]
  @ids Enum.map(@allowed, &elem(&1, 0))
  @words Map.new(@allowed)

  @doc "The accepted licences, the preferred first."
  @spec allowed() :: [String.t()]
  def allowed, do: @ids

  @doc """
  Picks the first accepted alternative of `expression` that `texts` has the words of, and
  returns it with the texts to print: all but those of the alternatives not taken.

  Apache-2.0's text is the same for everyone, so `apache` stands in where a package has
  none. The other licences name their copyright holder, and a missing text is an error.
  """
  @spec choose(String.t() | nil, [String.t()], String.t()) ::
          {:ok, [String.t()], [String.t()]} | {:error, String.t()}
  def choose(expression, texts, apache) do
    with {:ok, alternatives} <- parse(expression || "") do
      accepted =
        alternatives
        |> Enum.filter(fn ids -> Enum.all?(ids, &(&1 in @ids)) end)
        |> Enum.sort_by(fn ids -> ids |> Enum.map(&rank/1) |> Enum.sort(:desc) end)

      covered = Enum.find(accepted, fn ids -> Enum.all?(ids, &covered?(&1, texts)) end)

      cond do
        accepted == [] ->
          {:error, "#{expression} is not an accepted licence"}

        covered ->
          {:ok, covered,
           texts -- not_taken(texts, List.flatten(alternatives) -- covered, covered)}

        ["Apache-2.0"] in accepted ->
          {:ok, ["Apache-2.0"], [apache | texts]}

        true ->
          {:error, "no text for #{expression}"}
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
  @spec parse(String.t()) :: {:ok, [[String.t()]]} | {:error, String.t()}
  def parse(expression) do
    tokens =
      expression
      |> String.replace("/", " OR ")
      |> String.replace(["(", ")"], &" #{&1} ")
      |> String.split()

    case any(tokens) do
      {alternatives, []} -> {:ok, Enum.uniq(alternatives)}
      _incomplete -> {:error, "#{inspect(expression)} is not a licence expression"}
    end
  end

  defp any(tokens) do
    case all(tokens) do
      {left, ["OR" | rest]} -> with {right, rest} <- any(rest), do: {left ++ right, rest}
      result -> result
    end
  end

  defp all(tokens) do
    case one(tokens) do
      {left, ["AND" | rest]} ->
        with {right, rest} <- all(rest),
             do: {for(l <- left, r <- right, do: Enum.uniq(l ++ r)), rest}

      result ->
        result
    end
  end

  defp one(["(" | rest]) do
    case any(rest) do
      {inner, [")" | rest]} -> {inner, rest}
      _unclosed -> :error
    end
  end

  defp one([word | _rest]) when word in ~w[OR AND WITH )], do: :error
  defp one([id, "WITH", exception | rest]), do: {[["#{id} WITH #{exception}"]], rest}
  defp one([id | rest]), do: {[[id]], rest}
  defp one([]), do: :error

  defp rank(id), do: Enum.find_index(@ids, &(&1 == id))

  defp not_taken(texts, others, taken) do
    Enum.filter(texts, fn text ->
      Enum.any?(others, &covered?(&1, [text])) and not Enum.any?(taken, &covered?(&1, [text]))
    end)
  end

  defp covered?("GPL" <> _version, texts), do: Enum.any?(texts, &gnu?/1)
  defp covered?("LGPL" <> _version, texts), do: Enum.any?(texts, &gnu?/1)

  defp covered?(id, texts) do
    words = @words[id]
    words != nil and Enum.any?(texts, &(&1 |> squeeze() |> String.contains?(words)))
  end
end

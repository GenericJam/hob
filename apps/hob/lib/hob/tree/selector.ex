defmodule Hob.Tree.Selector do
  @moduledoc false
  # How a test names an element: by keywords. `Hob.Tree` and the helpers of `Hob.Test` all ask here,
  # so that a name means the same everywhere, and so does the message when nothing has it.

  alias Hob.Window.Shown

  @nearest 5
  @longest_text 40

  @doc "The entries of `Hob.Window.Shown` that a selector names, of those for which `counts?` is true."
  @spec choose([Shown.entry()], keyword(), (Shown.entry() -> boolean())) :: [Shown.entry()]
  def choose(entries, selector, counts? \\ fn _entry -> true end) do
    matches? = &(counts?.(&1) and matches?(&1, selector))

    if Keyword.has_key?(selector, :text),
      do: innermost(entries, matches?),
      else: Enum.filter(entries, matches?)
  end

  @doc "Raises unless it is keywords, and says how it is written here."
  @spec check!(term()) :: keyword()
  def check!(selector) do
    cond do
      Keyword.keyword?(selector) ->
        check_text!(selector)

      is_binary(selector) ->
        raise ArgumentError, "#{inspect(selector)} names no element. #{hint(selector, [])}"

      true ->
        raise ArgumentError,
              ~s|an element is named by keywords, such as id: "add" or text: "Add", | <>
                "not by #{inspect(selector)}"
    end
  end

  defp check_text!(selector) do
    for {:text, text} <- selector, not text?(text) do
      raise ArgumentError, "text: is a string with words in it or a regex, not #{inspect(text)}"
    end

    selector
  end

  defp text?(%Regex{}), do: true
  defp text?(text), do: is_binary(text) and String.trim(text) != ""

  @doc "What to write in place of a string that was meant to name one of these elements."
  @spec hint(String.t(), [Shown.entry()]) :: String.t()
  def hint(given, entries) do
    cond do
      id = Regex.run(~r/#([\w-]+)/u, given, capture: :all_but_first) ->
        "There are no CSS selectors: write id: #{inspect(hd(id))}"

      Enum.any?(entries, &(&1.element.attrs[:id] == given)) ->
        "For the element with that id write id: #{inspect(given)}"

      text?(given) and Enum.any?(entries, &says?(&1, given)) ->
        "For the element with that text write text: #{inspect(given)}"

      true ->
        "An element is named by its id, its text or its type: " <>
          "id: \"add\", text: \"Add\" or type: :ui_button"
    end
  end

  @doc "A selector as it is written in a call."
  @spec written(keyword()) :: String.t()
  def written(selector),
    do: Enum.map_join(selector, ", ", fn {name, value} -> "#{name}: #{inspect(value)}" end)

  @doc "These elements, a line for each, as they can be named."
  @spec lines([Shown.entry()]) :: String.t()
  def lines(entries), do: Enum.map_join(entries, &("\n    " <> named(&1)))

  @doc "Those most like what was asked for."
  @spec nearest([Shown.entry()], keyword()) :: [Shown.entry()]
  def nearest(entries, selector) do
    entries
    |> Enum.filter(&(&1.element.attrs[:id] != nil or Shown.said(&1) != ""))
    # Of two as alike the one that says less: the other is around it.
    |> Enum.sort_by(&{-likeness(&1, selector), String.length(Shown.said(&1))})
    |> Enum.take(@nearest)
  end

  defp named(entry) do
    attrs = entry.element.attrs
    id = if attrs[:id] != nil, do: [id: attrs[:id]], else: []

    text =
      case Shown.said(entry) do
        "" -> []
        text -> [text: shortened(text)]
      end

    written(id ++ [type: entry.element.type] ++ text)
  end

  # Still a part of what it says, so it can be copied into a test.
  defp shortened(text), do: text |> String.slice(0, @longest_text) |> String.trim()

  defp likeness(entry, selector) do
    selector
    |> Enum.map(fn
      {:text, %Regex{}} -> 0.0
      {:text, text} -> likeness(Shown.said(entry), text, String.length(text))
      {name, value} -> likeness(entry.element.attrs[name], value, @longest_text)
    end)
    |> Enum.max(fn -> 0.0 end)
  end

  defp likeness(has, wanted, length) when is_binary(has) and is_binary(wanted),
    do:
      has
      |> String.slice(0, length)
      |> String.downcase()
      |> String.jaro_distance(String.downcase(wanted))

  defp likeness(_has, _wanted, _length), do: 0.0

  defp matches?(%{element: %{type: type, attrs: attrs}} = entry, selector) do
    Enum.all?(selector, fn
      {:type, wanted} -> type == wanted
      {:text, wanted} -> says?(entry, wanted)
      {:id, wanted} when is_integer(wanted) -> attrs[:id] in [wanted, Hob.Schema.id_text(wanted)]
      {name, wanted} -> attrs[name] == wanted
    end)
  end

  defp says?(entry, %Regex{} = wanted), do: Shown.said(entry) =~ wanted
  defp says?(entry, wanted), do: String.contains?(Shown.said(entry), Shown.words(wanted))

  # A text is also in all that is around it. What is meant is the innermost. The entries are in
  # order, so from the end each element comes right after what is in it.
  defp innermost(entries, matches?) do
    {found, _depths} =
      entries
      |> Enum.reverse()
      |> Enum.reduce({[], MapSet.new()}, fn %{depth: depth} = entry, {found, around} ->
        inside? = MapSet.member?(around, depth)
        around = MapSet.delete(around, depth)

        cond do
          inside? -> {found, MapSet.put(around, depth - 1)}
          matches?.(entry) -> {[entry | found], MapSet.put(around, depth - 1)}
          true -> {found, around}
        end
      end)

    found
  end
end

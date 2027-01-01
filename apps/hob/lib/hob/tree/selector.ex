defmodule Hob.Tree.Selector do
  @moduledoc false
  # How a test names an element: by keywords. `Hob.Tree` and the helpers of `Hob.Test` all ask here,
  # so that a name means the same everywhere, and so does the message when nothing has it.

  alias Hob.Element.Name
  alias Hob.Tree.Known
  alias Hob.Window.Shown

  @shown 5
  @longest_text 40

  @doc "The entries of `Hob.Window.Shown` that a selector names, of those for which `counts?` is true."
  @spec choose([Shown.entry()], keyword(), (Shown.entry() -> boolean())) :: [Shown.entry()]
  def choose(entries, selector, counts? \\ fn _entry -> true end),
    do: choose(entries, selector, counts?, &Shown.reached/1)

  @doc "The same with other words of an element, such as `Shown.held/1`."
  @spec choose(
          [Shown.entry()],
          keyword(),
          (Shown.entry() -> boolean()),
          (Shown.entry() -> String.t())
        ) :: [Shown.entry()]
  def choose(entries, selector, counts?, says) do
    matches? = &(counts?.(&1) and matches?(&1, selector, says))

    if Keyword.has_key?(selector, :text),
      do: innermost(entries, matches?),
      else: Enum.filter(entries, matches?)
  end

  @doc "Those that say exactly the text, if there are any: the button Save, and not Save as."
  @spec exact([Shown.entry()], keyword()) :: [Shown.entry()]
  def exact(found, selector) do
    with text when is_binary(text) <- selector[:text],
         wanted = Shown.words(text),
         [_one | _more] = exact <- Enum.filter(found, &says_exactly?(&1, wanted)) do
      exact
    else
      _no_text_or_none -> found
    end
  end

  # A tab is one of the texts of its bar, and a button may have a tooltip beside its text.
  defp says_exactly?(entry, wanted),
    do: Shown.reached(entry) == wanted or wanted in Shown.parts(entry)

  @doc """
  Raises unless it is keywords that an element in reach of `entries` can have, and says how it is written
  here. Returns them as a tree has them: an integer `id:` as its text.
  """
  @spec check!(term(), [Shown.entry()]) :: keyword()
  def check!(selector, entries) do
    cond do
      selector == [] ->
        raise ArgumentError,
              ~s|which element? Name it by id: "add", text: "Add" or type: :ui_button|

      Keyword.keyword?(selector) ->
        Known.check!(selector, entries)

      is_binary(selector) ->
        raise ArgumentError, "#{inspect(selector)} names no element. #{hint(selector, entries)}"

      true ->
        raise ArgumentError,
              ~s|an element is named by keywords, such as id: "add" or text: "Add", | <>
                "not by #{inspect(selector)}"
    end
  end

  @doc "What to write in place of a string that was meant to name one of these elements."
  @spec hint(String.t(), [Shown.entry()]) :: String.t()
  def hint(given, entries) do
    cond do
      id = Regex.run(~r/#([\w-]+)/u, given, capture: :all_but_first) ->
        "There are no CSS selectors: write id: #{inspect(hd(id))}"

      Enum.any?(entries, &(&1.element.attrs[:id] == given)) ->
        "For the element with that id write id: #{inspect(given)}"

      text?(given) and Enum.any?(entries, &contains?(Shown.reached(&1), given)) ->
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

  @doc "Some elements, a line for each, as they can be named, and how many more there are."
  @spec lines([Shown.entry()]) :: String.t()
  def lines(entries) do
    {first, more} = Enum.split(entries, @shown)
    Enum.map_join(first, &("\n    " <> named(&1))) <> more(more, "\n    and ")
  end

  @doc "How many of a list aren't listed, or nothing."
  @spec more(list(), String.t()) :: String.t()
  def more([], _before), do: ""
  def more(left_out, before), do: "#{before}#{thousands(length(left_out))} more"

  @doc "The option with this text in its label, one with exactly that first."
  @spec option([map()], String.t() | Regex.t()) :: map() | nil
  def option(options, text) do
    (is_binary(text) && Enum.find(options, &(Shown.words(&1.label) == Shown.words(text)))) ||
      Enum.find(options, &contains?(Shown.words(&1.label), text))
  end

  @doc "What to do if several elements are meant: what to say, and which there are."
  @spec which([Shown.entry()], keyword()) :: String.t()
  def which(entries, selector) do
    "; say which:" <> lines(entries) <> whole(entries, selector[:text])
  end

  # If some of them say nothing else, a regex is how to mean those.
  defp whole(entries, text) when is_binary(text) do
    wanted = Shown.words(text)
    only = Enum.count(entries, &(Shown.reached(&1) == wanted))

    if only > 0 and only < length(entries) do
      exactly = wanted |> Regex.escape() |> String.replace("\\ ", " ")
      "\nFor what says nothing else write text: ~r/^#{exactly}$/"
    else
      ""
    end
  end

  defp whole(_entries, _no_text), do: ""

  defp thousands(number),
    do: number |> Integer.to_string() |> String.replace(~r/\B(?=(\d{3})+$)/, ",")

  @doc "Those most like what was asked for."
  @spec nearest([Shown.entry()], keyword()) :: [Shown.entry()]
  def nearest(entries, selector) do
    entries
    |> Enum.map(&{&1, Shown.reached(&1)})
    |> Enum.filter(fn {entry, says} ->
      says != "" or (entry.element.attrs[:id] != nil and not Keyword.has_key?(selector, :text))
    end)
    # Of two as alike the one that says less: the other is around it.
    |> Enum.sort_by(fn {entry, says} ->
      {-likeness(entry, says, selector), String.length(says)}
    end)
    |> Enum.take(@shown)
    |> Enum.map(&elem(&1, 0))
  end

  @doc "What would be meant if it weren't closed or hidden, and the element that is."
  @spec shut([Shown.entry()], keyword(), (Shown.entry() -> boolean())) ::
          {Shown.entry(), map()} | nil
  def shut(entries, selector, counts? \\ fn _entry -> true end) do
    if Keyword.has_key?(selector, :text) do
      entries
      |> choose(selector, counts?, &Shown.held/1)
      |> Enum.find_value(&with_shut/1)
    end
  end

  defp with_shut(%{shut: shut} = entry) when shut != nil, do: {entry, shut}

  defp with_shut(%{element: element} = entry),
    do: if(Shown.closed?(element), do: {entry, element})

  defp named(entry) do
    attrs = entry.element.attrs
    id = if attrs[:id] != nil and not Name.own?(attrs[:id]), do: [id: attrs[:id]], else: []

    text =
      case Shown.reached(entry) do
        "" -> []
        text -> [text: shortened(text)]
      end

    written(id ++ [type: entry.element.type] ++ text)
  end

  # Still a part of what it says, so it can be copied into a test.
  defp shortened(text), do: text |> String.slice(0, @longest_text) |> String.trim()

  defp likeness(entry, says, selector) do
    selector
    |> Enum.map(fn
      {:text, %Regex{}} -> 0.0
      {:text, text} -> alike(says, text, String.length(text))
      {:type, type} -> alike(entry.element.type, type, @longest_text)
      {name, value} -> alike(Known.value(entry.element, name), value, @longest_text)
    end)
    |> Enum.max(fn -> 0.0 end)
  end

  defp alike(same, same, _length), do: 1.0

  defp alike(has, wanted, length) when is_atom(has) and has != nil,
    do: alike(Atom.to_string(has), wanted, length)

  defp alike(has, wanted, length) when is_atom(wanted) and wanted != nil,
    do: alike(has, Atom.to_string(wanted), length)

  defp alike(has, wanted, length) when is_binary(has) and is_binary(wanted) do
    has
    |> String.slice(0, length)
    |> String.downcase()
    |> String.jaro_distance(String.downcase(wanted))
  end

  defp alike(_has, _wanted, _length), do: 0.0

  defp matches?(%{element: element} = entry, selector, says) do
    Enum.all?(selector, fn
      {:type, wanted} -> element.type == wanted
      {:text, wanted} -> contains?(says.(entry), wanted)
      {:id, wanted} -> element.attrs[:id] == wanted
      {name, nil} -> element.attrs[name] == nil
      {name, wanted} -> Known.value(element, name) == wanted
    end)
  end

  defp contains?(text, %Regex{} = wanted), do: text =~ wanted
  defp contains?(text, wanted), do: String.contains?(text, Shown.words(wanted))

  defp text?(text), do: is_binary(text) and String.trim(text) != ""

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

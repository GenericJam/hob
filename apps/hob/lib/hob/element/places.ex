defmodule Hob.Element.Places do
  @moduledoc """
  What an element that scrolls is known by when it has no ID, so that it keeps its position.

  Its number in the tree would change with everything that comes or goes before it. Its place in the
  templates doesn't: the function it is written in, and whether it is the first or the second there. The
  place counts within the nearest element around it that has an ID, so the rows of a `:for` are apart if
  they have IDs.

  Where a place is there twice, both are numbered, and the second becomes the first when that one goes. Only
  an ID helps then, so the log asks for one, once.
  """

  alias Hob.Element

  require Logger

  @typedoc "Where it is written, for the log: `MyApp.Main.list/1, line 12`. Only in development."
  @type source :: String.t() | nil

  @typedoc "What `Hob.Template` gives an element, and in a tree the number of those with the same."
  @type place ::
          {non_neg_integer(), source()}
          | {non_neg_integer(), source(), number :: non_neg_integer()}

  # The native side takes a number of 32 bits. 0 is no place there.
  @numbers 4_294_967_295

  @scrolling [:overflow, :overflow_x, :overflow_y]

  @doc """
  The place of the `number`th element that scrolls in a function. In a release nothing of the source is
  in it.
  """
  @spec new(Macro.Env.t(), pos_integer(), pos_integer()) :: {non_neg_integer(), source()}
  def new(caller, number, line) do
    {:erlang.phash2({{caller.module, caller.function}, number}, @numbers),
     if(development?(), do: source(caller, line))}
  end

  defp source(%{module: nil, file: file}, line), do: "#{Path.basename(file)}, line #{line}"
  defp source(%{module: module, function: nil}, line), do: "#{inspect(module)}, line #{line}"

  defp source(%{module: module, function: {name, arity}}, line),
    do: "#{Exception.format_mfa(module, name, arity)}, line #{line}"

  @doc "Whether a style makes an element scroll, in the light or in the dark."
  @spec scrolls?(Enumerable.t({atom(), term()}) | nil) :: boolean()
  def scrolls?(nil), do: false

  def scrolls?(style),
    do:
      Enum.any?(style, fn
        {:dark, dark} -> scrolls?(dark)
        {name, value} -> name in @scrolling and value == :scroll
      end)

  @doc "Numbers the places that are there more than once. Nearly always the tree stays as it is."
  @spec number(Element.t()) :: Element.t()
  def number(root) do
    counts = count(root, nil, %{})

    if Enum.any?(counts, fn {_place, count} -> count > 1 end) do
      if development?(), do: ask_for_ids(root, counts)
      root |> numbered(nil, %{}) |> elem(0)
    else
      root
    end
  end

  defp count(%Element{} = element, scope, counts) do
    id = id(element)

    counts =
      if element.place && !id,
        do: Map.update(counts, {scope, element.place}, 1, &(&1 + 1)),
        else: counts

    Enum.reduce(element.children, counts, &count(&1, id || scope, &2))
  end

  defp count(_text, _scope, counts), do: counts

  defp numbered(%Element{} = element, scope, seen) do
    id = id(element)

    {element, seen} =
      if element.place && !id do
        {hash, source} = element.place
        place = {scope, element.place}
        number = Map.get(seen, place, 0)
        {%{element | place: {hash, source, number}}, Map.put(seen, place, number + 1)}
      else
        {element, seen}
      end

    {children, seen} = Enum.map_reduce(element.children, seen, &numbered(&1, id || scope, &2))
    {%{element | children: children}, seen}
  end

  defp numbered(text, _scope, seen), do: {text, seen}

  defp id(%Element{attrs: attrs}), do: attrs |> Keyword.get(:id) |> Hob.Schema.id_text()

  @doc "Names the element for the native side, if it has no ID and a place."
  @spec put(map(), Element.t(), String.t() | nil) :: map()
  def put(%{id: id} = attrs, _element, _scope) when id not in [nil, ""], do: attrs

  def put(attrs, %Element{place: nil, type: type}, _scope) do
    if type == :scroll or scrolls?(attrs[:style]), do: ask_once(type)
    attrs
  end

  def put(attrs, %Element{place: {hash, _source, number}}, scope),
    do: Map.put(attrs, :__place__, :erlang.phash2({hash, number, scope}, @numbers) + 1)

  def put(attrs, %Element{place: {hash, source}} = element, scope),
    do: put(attrs, %{element | place: {hash, source, 0}}, scope)

  # Only where two really scroll now: a class behind a condition gives a place too.
  defp ask_for_ids(root, counts) do
    asked = for {{_scope, place}, count} when count > 1 <- counts, not asked?(place), do: place

    if asked != [] do
      for {{_scope, place}, count} when count > 1 <- scrolling(root, nil, %{}),
          do: ask_once(place)
    end
  end

  defp scrolling(%Element{} = element, scope, counts) do
    id = id(element)

    counts =
      if element.place && !id && scrolls_now?(element),
        do: Map.update(counts, {scope, element.place}, 1, &(&1 + 1)),
        else: counts

    Enum.reduce(element.children, counts, &scrolling(&1, id || scope, &2))
  end

  defp scrolling(_text, _scope, counts), do: counts

  defp scrolls_now?(%Element{type: :scroll}), do: true

  defp scrolls_now?(%Element{type: type, attrs: attrs}) do
    classes = Hob.Tailwind.join!(attrs[:class], "#{type} :class")
    scrolls?(Element.merge_styles(Hob.Tailwind.normalize(classes).style, attrs[:style]))
  end

  # A tree is made for every frame, and the same words would fill the log.
  defp ask_once(what) do
    if development?() and not asked?(what) do
      :persistent_term.put({__MODULE__, what}, true)
      Logger.warning(ask(what))
    end
  end

  defp asked?(what), do: :persistent_term.get({__MODULE__, what}, false)

  defp ask(type) when is_atom(type) do
    "a <#{type}> that scrolls has no id, and its class isn't written in its template. Give it an id: " <>
      "without one it can go back to the top when something before it comes or goes"
  end

  defp ask({_hash, source}) do
    "the element that scrolls in #{source} is in the window several times, and has no id. Give each an id, or the " <>
      "element around it: without one they can take each other's position when one of them goes"
  end

  defp development?, do: Code.ensure_loaded?(Mix) and Mix.env() in [:dev, :test]
end

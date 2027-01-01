defmodule Hob.Window.Overflow do
  @moduledoc """
  Says in development that a window's content is larger than the window, and nothing scrolls.

  What doesn't fit can't be seen or reached then, and nothing else says so. The native side measures
  it (`{:window, :overflow, excess}` of `Hob.Native`) and names the element by its number in the tree.
  Here it gets a name its author knows, and the class to write.
  """

  @ways [
    down: %{
      larger: "higher",
      class: "overflow-y-auto",
      scrolls: :overflow_y,
      limit: "min-h-0",
      before: "above"
    },
    across: %{
      larger: "wider",
      class: "overflow-x-auto",
      scrolls: :overflow_x,
      limit: "min-w-0",
      before: "left of"
    }
  ]

  @doc "A sentence for each way in which the content of the encoded tree is too large."
  @spec sentences(term(), Hob.Native.excess()) :: [String.t()]
  def sentences(tree, excess) do
    for {way, words} <- @ways, {points, before, index} <- List.wrap(excess[way]) do
      "its content is #{ceil(points)} points #{words.larger} than the window, and nothing scrolls. " <>
        advice(find(tree, index), way, words, ceil(before))
    end
  end

  # The tree may be another one by now.
  defp advice(nil, _way, words, _before),
    do: ~s(Give the element that is too large class="#{words.class}")

  # Nobody wrote the element around several roots, so it can't be given a class.
  defp advice([%{attrs: %{__roots__: true}}], _way, words, _before),
    do: ~s(Put everything in render/1 into one <div class="#{words.class}">)

  # Nothing scrolls to what is above an element or left of it, so the class alone wouldn't do.
  defp advice([element | around], way, words, before) when before > 0 do
    pushed =
      case pushed(element, way) do
        nil -> ""
        class -> ", or leave out #{class}"
      end

    "#{before} of them are #{words.before} it, where no scrolling gets to. Put what is in " <>
      ~s(#{name(element, around)} into a <div class="#{words.class}">#{pushed})
  end

  defp advice([element | around], way, words, _before) do
    case Enum.find(element.children, &scrolls?(&1, words.scrolls)) do
      nil ->
        ~s(Give #{name(element, around)} class="#{words.class}") <> limited(way, around)

      scrolling ->
        "#{name(scrolling, [element | around])} would scroll, but nothing limits its size. Give " <>
          limit(way, words, scrolling, [element | around])
    end
  end

  # What pushes the content over the start, as a class.
  defp pushed(element, way) do
    style = style(element)
    along? = if way == :down, do: column?(element), else: row?(element)

    case if(along?,
           do: {"justify", style[:justify_content]},
           else: {"items", style[:align_items]}
         ) do
      {name, place} when place in [:center, :end] -> "#{name}-#{place}"
      _not_pushed -> nil
    end
  end

  # An element that scrolls gets the height that is left in a column, and that of the row in a row.
  # Elsewhere it is as high as what is in it.
  defp limited(:down, [parent | _around]) do
    if column?(parent) or row?(parent),
      do: "",
      else: ~s(, and the element around it class="flex flex-col min-h-0")
  end

  defp limited(_way, _around), do: ""

  defp limit(way, words, scrolling, [element | around] = path) do
    cond do
      # In a row it is the other children that say how high it is, if they aren't stretched.
      way == :down and row?(element) and style(element)[:align_items] not in [nil, :stretch] ->
        ~s(#{name(scrolling, path)} class="h-full")

      column?(element) or row?(element) ->
        ~s(#{name(element, around)} class="#{words.limit}")

      true ->
        ~s(#{name(element, around)} class="#{column(way)} #{words.limit}")
    end
  end

  defp column(:down), do: "flex flex-col"
  defp column(:across), do: "flex"

  defp column?(element) do
    style = style(element)
    style[:display] == :flex and style[:flex_direction] in [:column, :column_reverse]
  end

  defp row?(element), do: style(element)[:display] == :flex and not column?(element)

  defp style(%{attrs: attrs}), do: attrs[:style] || []

  defp scrolls?(%{type: :scroll}, :overflow_y), do: true

  defp scrolls?(%{attrs: _attrs} = element, way) do
    style = style(element)
    style[way] == :scroll or (style[:overflow] == :scroll and style[way] == nil)
  end

  defp scrolls?(_text, _way), do: false

  # Never a text of it: that is the app's.
  defp name(element, around) do
    case {element.attrs[:id], around} do
      {id, _around} when is_binary(id) -> ~s(<#{element.type} id=#{inspect(id)}>)
      {nil, []} -> "the <#{element.type}> around everything"
      {nil, [parent | _]} -> "the #{place(element, parent)}<#{element.type}>#{within(around)}"
    end
  end

  # "2nd of 3" among those with its tag.
  defp place(element, parent) do
    case Enum.filter(parent.children, &match?(%{type: type} when type == element.type, &1)) do
      [_only] -> ""
      alike -> "#{ordinal(Enum.find_index(alike, &(&1 === element)) + 1)} "
    end
  end

  defp ordinal(1), do: "1st"
  defp ordinal(2), do: "2nd"
  defp ordinal(3), do: "3rd"
  defp ordinal(number), do: "#{number}th"

  defp within([%{attrs: %{id: id}, type: type} | _around]) when is_binary(id),
    do: " in <#{type} id=#{inspect(id)}>"

  defp within([%{attrs: %{__roots__: true}}]), do: " of render/1"
  defp within([%{type: type}]), do: " in the outermost <#{type}>"
  defp within([parent | around]), do: " in #{name(parent, around)}"

  # The element with that number, counted as the native side does, and those around it.
  defp find(tree, index) do
    case walk(tree, index, []) do
      {:found, path} -> path
      _left -> nil
    end
  end

  defp walk(%{type: _type} = element, 0, around), do: {:found, [element | around]}

  # A text element is one, with what is in it.
  defp walk(%{type: type}, left, _around) when type in [:text, :ui_rich_text], do: left - 1

  defp walk(%{children: children} = element, left, around) do
    Enum.reduce_while(children, left - 1, fn child, left ->
      case walk(child, left, [element | around]) do
        {:found, _path} = found -> {:halt, found}
        left -> {:cont, left}
      end
    end)
  end

  defp walk(_text, left, _around), do: left - 1
end

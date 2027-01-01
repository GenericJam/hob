defmodule Hob.Window.Overflow do
  @moduledoc """
  Says in development that a window's content is larger than the window, and nothing scrolls.

  What doesn't fit can't be seen or reached then, and nothing else says so. The native side measures
  it (`{:window, :overflow, excess}` of `Hob.Native`) and names the element by its number in the tree.
  Here it gets a name its author knows, and the class to write.
  """

  @ways [
    down: %{larger: "higher", class: "overflow-y-auto", scrolls: :overflow_y, limit: "min-h-0"},
    across: %{larger: "wider", class: "overflow-x-auto", scrolls: :overflow_x, limit: "min-w-0"}
  ]

  @doc "A sentence for each way in which the content of the encoded tree is too large."
  @spec sentences(term(), Hob.Native.excess()) :: [String.t()]
  def sentences(tree, excess) do
    for {way, words} <- @ways, {points, index} <- List.wrap(excess[way]) do
      "its content is #{ceil(points)} points #{words.larger} than the window, and nothing scrolls. " <>
        advice(find(tree, index), way, words)
    end
  end

  # The tree may be another one by now.
  defp advice(nil, _way, words), do: ~s(Give the element that is too large class="#{words.class}")

  defp advice([element | around], way, words) do
    case Enum.find(element.children, &scrolls?(&1, words.scrolls)) do
      nil ->
        ~s(Give #{name(element, around)} class="#{words.class}") <> limited(way, around)

      scrolling ->
        "#{name(scrolling, [element | around])} would scroll, but nothing limits its size. Give " <>
          ~s(#{name(element, around)} class="#{column(way)} #{words.limit}")
    end
  end

  # In a column an element that scrolls gets the height that is left. Elsewhere it is as high as what
  # is in it.
  defp limited(:down, [parent | _around]) do
    if column?(parent),
      do: "",
      else: ~s(, and the element around it class="flex flex-col min-h-0")
  end

  defp limited(_way, _around), do: ""

  defp column(:down), do: "flex flex-col"
  defp column(:across), do: "flex"

  defp column?(%{attrs: attrs}) do
    style = attrs[:style] || []
    style[:display] == :flex and style[:flex_direction] in [:column, :column_reverse]
  end

  defp scrolls?(%{type: :scroll}, :overflow_y), do: true

  defp scrolls?(%{attrs: attrs}, way) do
    style = attrs[:style] || []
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
    alike = Enum.filter(parent.children, &match?(%{type: type} when type == element.type, &1))
    number = Enum.find_index(alike, &(&1 === element))

    if length(alike) > 1, do: "#{ordinal(number + 1)} ", else: ""
  end

  defp ordinal(1), do: "1st"
  defp ordinal(2), do: "2nd"
  defp ordinal(3), do: "3rd"
  defp ordinal(number), do: "#{number}th"

  defp within([%{attrs: %{id: id}, type: type} | _around]) when is_binary(id),
    do: " in <#{type} id=#{inspect(id)}>"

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

defmodule Hob.Tree do
  @moduledoc """
  Finds elements in a tree, that of a window or one of `Hob.Element`s.

  An element is named by keywords: `id:`, `type:`, any other attribute, and `text:`.

      find!(tree, id: "save")
      all(tree, type: :ui_button, disabled: true)
      find!(tree, text: "Delete")
      find!(tree, id: "tasks", text: ~r/^Buy/)

  `text:` is what the element says on the screen: the label it has, or the text in it. It is a part of
  that, or a regex. A text is also in all the elements around it; the innermost is found, or with other
  keywords the innermost that fits them too. What is closed or hidden, such as the content of a dialog
  that isn't open, says nothing. By its `id:` it is found.
  """

  alias Hob.Element
  alias Hob.Tree.Selector
  alias Hob.Window.Shown

  @type element_node :: Element.t() | map()
  @type selector :: keyword()

  @doc "Returns all nodes in depth-first order."
  @spec walk(element_node()) :: [element_node()]
  def walk(%{type: _type} = node), do: [node | node |> children() |> Enum.flat_map(&walk/1)]
  def walk(_leaf), do: []

  @doc "Returns every node matching a selector, in order."
  @spec all(element_node(), selector()) :: [element_node()]
  def all(tree, selector), do: tree |> chosen(selector) |> Enum.map(& &1.node)

  @doc "Returns the first matching node, or nil."
  @spec find(element_node(), selector()) :: element_node() | nil
  def find(tree, selector), do: tree |> all(selector) |> List.first()

  @doc "Returns the matching node. Raises if there is none or more than one, and says which there are."
  @spec find!(element_node(), selector()) :: element_node()
  def find!(tree, selector), do: one!(tree, selector).node

  @doc "Returns the root-to-node path for the first match."
  @spec path(element_node(), selector()) :: [element_node()] | nil
  def path(tree, selector) do
    case chosen(tree, selector) do
      [] -> nil
      [%{place: place} | _others] -> tree |> entries() |> Enum.take(place + 1) |> path()
    end
  end

  # To the last of these. What comes before it and is less deep than all between them is around it.
  defp path(entries) do
    {path, _depth} =
      entries
      |> Enum.reverse()
      |> Enum.reduce({[], :infinity}, fn
        %{depth: depth, node: node}, {path, below} when depth < below -> {[node | path], depth}
        _beside, found -> found
      end)

    path
  end

  @doc "Returns whether an element node matches every selector attribute."
  @spec matches?(element_node(), selector()) :: boolean()
  def matches?(node, selector) do
    [entry | _inside] = entries(node)
    counts? = &(&1.depth == 0)
    Selector.choose([entry], Selector.check!(selector), counts?) != []
  end

  @doc false
  # The one entry of `Hob.Window.Shown` that is meant, with the `:node` it is for.
  @spec one!(element_node(), selector()) :: map()
  def one!(tree, selector) do
    case chosen(tree, selector) do
      [entry] ->
        entry

      [] ->
        raise ArgumentError,
              "no element has #{Selector.written(selector)}" <>
                near(tree |> entries() |> Selector.nearest(selector))

      several ->
        raise ArgumentError,
              "#{length(several)} elements have #{Selector.written(selector)}; say which:" <>
                Selector.lines(several)
    end
  end

  defp near([]), do: ", and none has an id or a text"
  defp near(entries), do: "; the nearest there are:" <> Selector.lines(entries)

  @doc false
  @spec chosen(element_node(), selector()) :: [map()]
  def chosen(tree, selector), do: tree |> entries() |> Selector.choose(Selector.check!(selector))

  # `walk/1` and `Shown.entries/1` go through the tree in the same order.
  defp entries(tree) do
    [walk(tree), tree |> plain() |> Shown.entries()]
    |> Enum.zip()
    |> Enum.with_index(fn {node, entry}, place ->
      Map.merge(entry, %{node: node, place: place})
    end)
  end

  # Elements have their attributes as a list.
  defp plain(%{type: type} = node) do
    attrs = node |> Map.get(:attrs, %{}) |> Map.new()
    %{type: type, attrs: attrs, children: node |> children() |> Enum.map(&plain/1)}
  end

  defp plain(leaf), do: leaf

  defp children(node), do: Map.get(node, :children, [])
end

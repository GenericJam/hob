defmodule Hob.Tree do
  @moduledoc """
  Finds elements in a `Hob.Window` of a test, or in a tree: what `Hob.Test.tree/1` returns, or the
  `Hob.Element`s of a view. `use Hob.Test` imports `all/2`, `find/2`, `find!/2` and `path/2`.

  An element is named by keywords: `id:`, `type:`, `text:` and any other attribute it has in the template.

      find!(window, id: "save")
      all(window, type: :ui_button, disabled: true)
      find!(window, text: "Delete")
      find!(window, id: "tasks", text: ~r/^Buy/)

  `type:` is `:button` for a `<button>` and `:ui_button` for a `<UI.button>`. A name that no element can
  have raises, and so does a value of another kind, such as `disabled: "true"`. Otherwise a test that
  something isn't there would pass whatever is there.

  `text:` is what the element says on the screen: its label, the text in it, the labels of tabs and of the
  options that are drawn, a line of code, a rich text. It is a part of that, or a regex. Not what was typed
  into a field, nor its placeholder: those are `value:` and `placeholder:`. Nor the text of a `tooltip`, which
  is there only under the pointer.

  A text is also in all the elements around it; the innermost is found, or with other keywords the innermost
  that fits them too. What is closed or hidden, such as the content of a dialog that isn't open, says
  nothing. By its `id:` it is found. What shows while the pointer is over it, as with
  `invisible group-hover:visible`, counts.

  Where one element is meant, as in `find!/2` and `Hob.Test.click/3`, one that says exactly the text, or
  whose label or content does, is meant before those that say more.
  """

  alias Hob.Element
  alias Hob.Test
  alias Hob.Tree.Selector
  alias Hob.Window.Shown

  @type element_node :: Element.t() | map()
  @type selector :: keyword()
  @type source :: Test.Window.t() | element_node() | [element_node() | String.t()]

  @doc "Returns all nodes in depth-first order."
  @spec walk(element_node()) :: [element_node()]
  def walk(%{type: _type} = node), do: [node | node |> children() |> Enum.flat_map(&walk/1)]
  def walk(_leaf), do: []

  @doc "Returns every node of a window or a tree matching a selector, in order."
  @spec all(source(), selector()) :: [element_node()]
  def all(tree, selector), do: tree |> chosen(selector) |> Enum.map(& &1.node)

  @doc "Returns the first matching node, or nil."
  @spec find(source(), selector()) :: element_node() | nil
  def find(tree, selector) do
    case tree |> chosen(selector) |> Selector.exact(selector) do
      [] -> nil
      [entry | _others] -> entry.node
    end
  end

  @doc "Returns the matching node. Raises if there is none or more than one, and says which there are."
  @spec find!(source(), selector()) :: element_node()
  def find!(tree, selector), do: one!(tree, selector).node

  @doc "Returns the root-to-node path for the first match."
  @spec path(source(), selector()) :: [element_node()] | nil
  def path(source, selector) do
    entries = entries(source)

    case Selector.choose(entries, Selector.check!(selector, entries)) do
      [] -> nil
      found -> entries |> to(hd(Selector.exact(found, selector))) |> Enum.map(& &1.node)
    end
  end

  @doc false
  # An entry and those around it, the outermost first. What comes before it and is less deep than all
  # between them is around it.
  @spec to([map()], map()) :: [map()]
  def to(entries, %{place: place}) do
    {path, _depth} =
      entries
      |> Enum.take(place + 1)
      |> Enum.reverse()
      |> Enum.reduce({[], :infinity}, fn
        %{depth: depth} = entry, {path, below} when depth < below -> {[entry | path], depth}
        _beside, found -> found
      end)

    path
  end

  @doc "Returns whether an element node matches every selector attribute."
  @spec matches?(element_node(), selector()) :: boolean()
  def matches?(node, selector) do
    [entry | _inside] = entries = entries(node)
    Selector.choose([entry], Selector.check!(selector, entries)) != []
  end

  @doc false
  # The one entry of `Hob.Window.Shown` that is meant, with the `:node` it is for.
  @spec one!(source(), selector()) :: map()
  def one!(source, selector) do
    source |> entries() |> one_of!(selector)
  end

  @doc false
  # The same of `entries/1`.
  @spec one_of!([map()], selector()) :: map()
  def one_of!(entries, selector) do
    selector = Selector.check!(selector, entries)

    case entries |> Selector.choose(selector) |> Selector.exact(selector) do
      [entry] ->
        entry

      [] ->
        raise ArgumentError,
              "no element has #{Selector.written(selector)}" <> instead(entries, selector)

      several ->
        raise ArgumentError,
              "#{length(several)} elements have #{Selector.written(selector)}" <>
                Selector.which(several, selector)
    end
  end

  defp instead(entries, selector) do
    with nil <- Selector.shut(entries, selector),
         [] <- Selector.nearest(entries, selector) do
      ", and none has an id or a text"
    else
      {_entry, shut} ->
        " on the screen: it is in the #{Shown.described(shut)}, which #{Shown.why_shut(shut)}"

      nearest ->
        "; the nearest there are:" <> Selector.lines(nearest)
    end
  end

  @doc false
  @spec chosen(source(), selector()) :: [map()]
  def chosen(source, selector) do
    entries = entries(source)
    Selector.choose(entries, Selector.check!(selector, entries))
  end

  # `walk/1` and `Shown.entries/1` go through the tree in the same order.
  @doc false
  @spec entries(source()) :: [map()]
  def entries(%Test.Window{} = window), do: window |> Test.Window.tree() |> entries()

  def entries(%{type: _type} = tree), do: entries([tree])

  # What a component with several elements at its root returns.
  def entries([_root | _roots] = roots) do
    unless Enum.all?(roots, &(is_struct(&1, Element) or match?(%{type: _}, &1) or text?(&1))),
      do: not_searched!(roots)

    [Enum.flat_map(roots, &walk/1), Enum.flat_map(roots, &(&1 |> plain() |> Shown.entries()))]
    |> Enum.zip()
    |> Enum.with_index(fn {node, entry}, place ->
      Map.merge(entry, %{node: node, place: place})
    end)
  end

  def entries(other), do: not_searched!(other)

  defp text?(text), do: is_binary(text) or is_number(text)

  @spec not_searched!(term()) :: no_return()
  defp not_searched!(other) do
    raise ArgumentError,
          "elements are looked for in a window or a tree, not in #{Hob.ValueKind.name(other)}"
  end

  # Elements have their attributes as a list, and an `id` may be an integer there.
  defp plain(%{type: type} = node) do
    attrs = node |> Map.get(:attrs, %{}) |> Map.new() |> Hob.Schema.text_ids()
    %{type: type, attrs: attrs, children: node |> children() |> Enum.map(&plain/1)}
  end

  defp plain(leaf), do: leaf

  defp children(node), do: Map.get(node, :children, [])
end

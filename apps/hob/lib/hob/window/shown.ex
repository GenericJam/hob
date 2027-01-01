defmodule Hob.Window.Shown do
  @moduledoc """
  What of a window's tree is on the screen, as far as the tree says so.

  A template also has what is shut: the content of a dialog that isn't open, the items of a menu, a
  folded part of an accordion. The native side draws none of it, so nobody can read or click it.
  `Hob.Inspector` sees that by looking at the screen. `Hob.Test`, which has none, asks here, and this
  is the only place with the rule.

  It takes a tree of `Hob.Window.Written`. Nobody can get at:

    * the content of a `ui_dialog` or `ui_popover` and the items of a `ui_dropdown_menu` that aren't
      `open`, and such a dialog's title;
    * what is in a `ui_accordion_item` that isn't in the accordion's `expanded`, but for its title;
    * what is in a `ui_sidebar` with `collapsible="offcanvas"` that is `collapsed`;
    * what has the class `hidden` or `invisible`, and all that is in it. If the group
      it is in can make it visible, as in `invisible group-hover:visible`, a person gets at it with the
      pointer: it isn't drawn, and it can be clicked. That goes for boxes, as a `<div>` or `<button>`, and
      not for the controls of `Hob.UI`, which take no state styles. With `hover:visible` it can't, as in a browser:
      the pointer isn't told of what is hidden.

  A tab bar has no content of its own, and of a tree the app gives only the rows that are unfolded:
  there the template decides already. Rows that are scrolled away, and what is behind something else,
  can't be told from a tree.

  The E2E test `test_helpers_test.exs` clicks in a real window for each of these, and compares.
  """

  @overlays %{
    ui_dialog: :ui_dialog_content,
    ui_popover: :ui_popover_content,
    ui_dropdown_menu: :ui_dropdown_menu_item
  }

  @top %{shut: nil, drawn?: true, parent: nil, above: nil, depth: 0}

  @typedoc """
  An element, and what is known of it. `:shut` is why nobody can get at it: the element it is in, or it
  itself, that is closed or hidden. `:disabled?` is only about itself, as on the screen: a button in a
  disabled accordion works. `:depth` is how many elements it is in, and `:up` is for `said/1`.
  """
  @type entry :: %{
          element: map(),
          shut: map() | nil,
          disabled?: boolean(),
          depth: non_neg_integer(),
          up: map()
        }

  @doc "Every element, in order."
  @spec entries(term()) :: [entry()]
  def entries(tree), do: entries(tree, @top)

  defp entries(%{type: _type, children: children} = element, up) do
    at = at(element, up)

    [
      %{
        element: element,
        shut: at.shut,
        disabled?: disabled?(element),
        depth: up.depth,
        up: up
      }
      | Enum.flat_map(children, &entries(&1, at))
    ]
  end

  defp entries(_text, _up), do: []

  defp disabled?(%{type: :ui_button, attrs: %{loading: true}}), do: true

  defp disabled?(%{attrs: attrs}), do: attrs[:disabled] == true

  @doc "The words that are drawn, in order: texts, titles and labels."
  @spec text(term()) :: String.t()
  def text(tree), do: tree |> words(@top) |> IO.iodata_to_binary() |> words()

  @doc "The words that are drawn of an element where it is: none if it is in something closed."
  @spec said(entry()) :: String.t()
  def said(%{element: element, up: up}),
    do: element |> words(up) |> IO.iodata_to_binary() |> words()

  @doc "A text with single spaces, as the others here give theirs."
  @spec words(String.t()) :: String.t()
  def words(text), do: text |> String.split() |> Enum.join(" ")

  defp words(%{type: type, attrs: attrs, children: children} = element, up) do
    at = at(element, up)
    named? = at.drawn? and not (type == :ui_dialog and closed?(element))
    names = if named?, do: [:title, :label], else: []
    own = for name <- names, text = attrs[name], is_binary(text), do: [text, " "]
    [" ", own, Enum.map(children, &words(&1, at)), " "]
  end

  defp words(text, up) when is_binary(text) or is_number(text),
    do: if(up.drawn? and not cut?(nil, up), do: to_string(text), else: "")

  defp words(_other, _up), do: ""

  @doc "Whether an overlay is closed. False for any other element."
  @spec closed?(map()) :: boolean()
  def closed?(%{type: type, attrs: attrs}),
    do: is_map_key(@overlays, type) and attrs[:open] != true

  # How things are at `element`, from how they are at what it is in.
  defp at(element, up) do
    style = style(element)
    invisible? = style[:visibility] == :hidden

    shut =
      cond do
        up.shut -> up.shut
        cut?(element.type, up) -> up.parent
        style[:display] == :none -> element
        invisible? and not appears?(element.type, style[:states]) -> element
        true -> nil
      end

    %{
      shut: shut,
      drawn?: up.drawn? and shut == nil and not invisible?,
      parent: element,
      above: up.parent,
      depth: up.depth + 1
    }
  end

  # Whether the pointer over its group can make it visible.
  defp appears?(type, states) when is_map(states) do
    takes_states?(type) and
      Enum.any?(states, fn {state, paint} ->
        paint[:visibility] == :visible and
          (state in [:group_hover, :group_active] or is_tuple(state))
      end)
  end

  defp appears?(_type, _none), do: false

  # Only boxes do. A control paints its own states, so an invisible one stays so.
  defp takes_states?(type) when type in [:text, :img, :text_input, :text_surface], do: false
  defp takes_states?(type), do: not match?("ui_" <> _, Atom.to_string(type))

  # Whether what the child is in doesn't draw it.
  defp cut?(child, %{parent: %{type: type} = parent}) when is_map_key(@overlays, type),
    do: child == @overlays[type] and closed?(parent)

  defp cut?(_child, %{
         parent: %{type: :ui_accordion_item} = item,
         above: %{type: :ui_accordion} = all
       }),
       do: item.attrs[:id] not in List.wrap(all.attrs[:expanded])

  defp cut?(_child, %{parent: %{type: :ui_sidebar, attrs: attrs}}),
    do: attrs[:collapsed] == true and attrs[:collapsible] == "offcanvas"

  defp cut?(_child, _up), do: false

  defp style(%{attrs: %{style: style}}) when is_list(style) or is_map(style), do: Map.new(style)
  defp style(_element), do: %{}
end

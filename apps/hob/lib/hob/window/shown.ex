defmodule Hob.Window.Shown do
  @moduledoc """
  What of a window's tree is on the screen, as far as the tree says so.

  A template also has what is shut: the content of a dialog that isn't open, the items of a menu, a
  folded part of an accordion. The native side draws none of it, so nobody can read or click it.
  `Hob.Inspector` sees that by looking at the screen. `Hob.Test`, which has none, asks here, and this
  is the only place with the rule.

  It takes a tree of `Hob.Window.Written`. Not drawn are:

    * the content of a `ui_dialog` or `ui_popover` and the items of a `ui_dropdown_menu` that aren't
      `open`, and such a dialog's title;
    * what is in a `ui_accordion_item` that isn't in the accordion's `expanded`, but for its title;
    * what is in a `ui_sidebar` with `collapsible="offcanvas"` that is `collapsed`;
    * whatever has the class `hidden`, or `invisible`. In something invisible, what has `visible` is
      drawn.

  A tab bar has no content of its own, and of a tree the app gives only the rows that are unfolded:
  there the template decides already. Rows that are scrolled away, and what is behind something else,
  can't be told from a tree.
  """

  @overlays %{
    ui_dialog: :ui_dialog_content,
    ui_popover: :ui_popover_content,
    ui_dropdown_menu: :ui_dropdown_menu_item
  }

  @top %{shut: nil, drawn?: true, visible?: true, disabled?: false, parent: nil, above: nil}

  @typedoc """
  An element, and what is known of it. `:shut` is why nobody can do anything with it: the element it is
  in, or it itself, that is closed or hidden. `:disabled?` is true in something disabled too.
  """
  @type entry :: %{element: map(), shut: map() | nil, disabled?: boolean()}

  @doc """
  Every element, in order.

  An overlay without `on_change` opens by itself when its trigger is clicked, and the tree never says
  so. So what is in one isn't shut here, though `text/1` leaves it out.
  """
  @spec entries(term()) :: [entry()]
  def entries(tree), do: entries(tree, @top)

  defp entries(%{type: _type, children: children} = element, up) do
    at = at(element, up)

    [
      %{
        element: element,
        shut: at.shut || unless(at.visible?, do: element),
        disabled?: at.disabled?
      }
      | Enum.flat_map(children, &entries(&1, at))
    ]
  end

  defp entries(_text, _up), do: []

  @doc "The words that are drawn, in order: texts, titles and labels."
  @spec text(term()) :: String.t()
  def text(tree),
    do: tree |> words(@top) |> IO.iodata_to_binary() |> String.split() |> Enum.join(" ")

  defp words(%{type: _type, attrs: attrs, children: children} = element, up) do
    at = at(element, up)

    attrs =
      if at.drawn? and at.visible? and not closed?(element, :ui_dialog), do: attrs, else: %{}

    own = for name <- [:title, :label], text = attrs[name], is_binary(text), do: [text, " "]
    [" ", own, Enum.map(children, &words(&1, at)), " "]
  end

  defp words(text, up) when is_binary(text) or is_number(text) do
    if up.drawn? and up.visible? and not cut?(nil, up), do: to_string(text), else: ""
  end

  defp words(_other, _up), do: ""

  @doc "Whether an overlay is closed, as far as the tree says so. False for any other element."
  @spec closed?(map()) :: boolean()
  def closed?(%{type: type} = element), do: closed?(element, type)

  defp closed?(%{type: type, attrs: attrs}, type),
    do: is_map_key(@overlays, type) and attrs[:open] != true

  defp closed?(_element, _type), do: false

  # How things are at `element`, from how they are at what it is in.
  defp at(element, up) do
    {shut_by, drawn?} = shut_by(element, up)

    %{
      shut: up.shut || shut_by,
      drawn?: up.drawn? and drawn?,
      visible?: visible?(style(element)[:visibility], up.visible?),
      disabled?: up.disabled? or element.attrs[:disabled] == true,
      parent: element,
      above: up.parent
    }
  end

  # What keeps the element shut, and whether it is drawn: one that a person can open without the app
  # is neither.
  defp shut_by(element, up) do
    cond do
      cut?(element.type, up) -> {if(not opens_itself?(up.parent), do: up.parent), false}
      style(element)[:display] == :none -> {element, false}
      true -> {nil, true}
    end
  end

  defp visible?(:hidden, _around), do: false
  defp visible?(:visible, _around), do: true
  defp visible?(_none, around), do: around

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

  defp opens_itself?(%{type: type, attrs: attrs, children: children}) do
    is_map_key(@overlays, type) and attrs[:on_change] == nil and
      (type != :ui_dialog or Enum.any?(children, &match?(%{type: :ui_dialog_trigger}, &1)))
  end

  defp style(%{attrs: %{style: style}}) when is_list(style) or is_map(style), do: style
  defp style(_element), do: %{}
end

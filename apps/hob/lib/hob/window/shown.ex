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

  # Of these every option is drawn, and of a list that unfolds only the chosen one.
  @with_options [:ui_tabs, :ui_radio_group]
  @with_choice [:ui_select, :ui_combobox]

  # These draw their `text`. That of a tooltip is only there under the pointer.
  @with_text [:ui_code_line, :ui_rich_text]

  @doc """
  The words that are drawn, in order: texts, titles and labels, also those of tabs and options, of lines of
  code and of rich texts. Not what was typed into a field, nor its placeholder, nor a tooltip.
  """
  @spec text(term()) :: String.t()
  def text(tree), do: tree |> words(@top, :drawn) |> joined()

  @doc "The words that are drawn of an element where it is: none if it is in something closed."
  @spec said(entry()) :: String.t()
  def said(%{element: element, up: up}), do: element |> words(up, :drawn) |> joined()

  @doc "The same, and what the pointer makes visible, as with `invisible group-hover:visible`."
  @spec reached(entry()) :: String.t()
  def reached(%{element: element, up: up}), do: element |> words(up, :reached) |> joined()

  @doc """
  What `reached/1` is made of: the label, each option, and what is in the element. The `title` of a box
  isn't among them, which is its tooltip.
  """
  @spec parts(entry()) :: [String.t()]
  def parts(%{element: element, up: up}) do
    at = at(element, up)
    boxed? = not String.starts_with?(Atom.to_string(element.type), "ui_")

    own =
      for {name, text} <- own(element, at, :reached),
          not (boxed? and name == :title),
          do: words(text)

    [joined(Enum.map(element.children, &words(&1, at, :reached))) | own]
  end

  @doc "The words an element has, whether they are on the screen or not."
  @spec held(entry()) :: String.t()
  def held(%{element: element, up: up}), do: element |> words(up, :held) |> joined()

  @doc "What is always there of a dialog, popover or menu: its label and its trigger."
  @spec outside(entry()) :: String.t()
  def outside(%{element: %{type: type} = element, up: up}) do
    content = @overlays[type]
    trigger = Enum.reject(element.children, &match?(%{type: ^content}, &1))
    attrs = Map.delete(element.attrs, :title)
    %{element | attrs: attrs, children: trigger} |> words(up, :reached) |> joined()
  end

  @doc "Whether it is a dialog, a popover or a menu."
  @spec overlay?(atom()) :: boolean()
  def overlay?(type), do: is_map_key(@overlays, type)

  @doc "A text with single spaces, as the others here give theirs."
  @spec words(String.t()) :: String.t()
  def words(text), do: text |> String.split() |> Enum.join(" ")

  @doc "The options an element has on the screen, `%{label: label, value: value}`."
  @spec options(map()) :: [map()]
  def options(%{type: type, attrs: %{options: options}})
      when type in @with_options and is_list(options),
      do: options

  def options(%{type: type, attrs: %{options: options} = attrs})
      when type in @with_choice and is_list(options),
      do: Enum.filter(options, &(&1.value == attrs[:value]))

  def options(_element), do: []

  defp joined(words), do: words |> IO.iodata_to_binary() |> words()

  defp words(%{type: _type, children: children} = element, up, which) do
    at = at(element, up)

    own = for {_name, text} <- own(element, at, which), do: [text, " "]
    [" ", own, Enum.map(children, &words(&1, at, which)), " "]
  end

  defp words(text, up, which) when is_binary(text) or is_number(text) do
    if shows?(up, which) and (which == :held or not cut?(nil, up)), do: to_string(text), else: ""
  end

  defp words(_other, _up, _which), do: ""

  # What it says itself, beside what is in it.
  defp own(%{type: type, attrs: attrs} = element, at, which) do
    if shows?(at, which) and not (which != :held and type == :ui_dialog and closed?(element)) do
      names = if type in @with_text, do: [:title, :label, :text], else: [:title, :label]
      given = for name <- names, text = attrs[name], is_binary(text), do: {name, text}
      given ++ for(%{label: label} <- options(element), do: {:option, label})
    else
      []
    end
  end

  defp shows?(at, :drawn), do: at.drawn?
  defp shows?(at, :reached), do: at.shut == nil
  defp shows?(_at, :held), do: true

  @doc "Whether an overlay is closed. False for any other element."
  @spec closed?(map()) :: boolean()
  def closed?(%{type: type, attrs: attrs}),
    do: is_map_key(@overlays, type) and attrs[:open] != true

  @doc "An element in a message: `ui_dialog \"ask\"`."
  @spec described(map()) :: String.t()
  def described(%{type: type, attrs: %{id: id}}) when id != nil, do: "#{type} #{inspect(id)}"
  def described(%{type: type}), do: "#{type}"

  @doc "How the `:shut` of an entry hides what is in it: `is closed`."
  @spec why_shut(map()) :: String.t()
  def why_shut(%{type: type} = element) do
    cond do
      closed?(element) -> "is closed"
      type in [:ui_accordion_item, :ui_sidebar] -> "is folded"
      true -> "is hidden"
    end
  end

  # How things are at `element`, from how they are at what it is in.
  defp at(element, up) do
    style = style(element)
    invisible? = style[:visibility] == :hidden

    shut =
      cond do
        up.shut -> up.shut
        cut?(element.type, up) -> up.parent
        not ever_seen?(element.type, style) -> element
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

  @doc false
  # Whether an element with this style is ever seen: also if its group has to make it visible.
  def ever_seen?(type, style) do
    style[:display] != :none and
      (style[:visibility] != :hidden or appears?(type, style[:states]))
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

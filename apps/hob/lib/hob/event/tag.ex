defmodule Hob.Event.Tag do
  @moduledoc """
  Takes the tags of `on_click`, `on_change` and the others to the native side and back.

  `on_submit={tag}` arrives as `{:submit, tag, value}`, and so for every event here: the word after
  `on_` is the first element of the message. A tag is any term, and comes back as it was.

  The native side only knows events by a string, which is what `phx-click="save"` gives it. So a tag
  travels as a string that has the whole term in it, with the kind of event it is for. It needs the
  kind because the native side reports some of them alike: which row to open and which one was
  chosen are both a new value to it. The native side keeps no table of tags, and an event still
  finds its tag when the tree it came from has been replaced.

  `nil` is not a tag: `on_click={nil}` is an element nobody can click.
  """

  alias Hob.Element.RefusedError

  # Each kind, and the attribute the native side reads.
  @events [
    click: :"phx-click",
    change: :"phx-change",
    submit: :"phx-submit",
    select: :"phx-select",
    activate: :"phx-activate",
    toggle: :"phx-toggle",
    cell_change: :"phx-cell-change",
    sort: :"phx-sort",
    link: :"phx-link",
    search: :"phx-search",
    release: :"phx-release",
    range: :"phx-range",
    confirm: :"phx-confirm",
    focus: :"phx-focus",
    blur: :"phx-blur",
    pointer: :"phx-pointer",
    bounds: :"phx-bounds-change",
    scroll: :"phx-scroll",
    keydown: :"phx-keydown",
    keyup: :"phx-keyup",
    drag_start: :"phx-item-drag-start",
    drag_over: :"phx-item-drag-over",
    drag_end: :"phx-item-drag-end",
    drop: :"phx-item-drop",
    drag_enter: :"phx-drag-enter",
    drag_leave: :"phx-drag-leave",
    copy: :"phx-copy",
    paste: :"phx-clipboard-read",
    file: :"phx-file-read",
    transaction: :"phx-transaction",
    selection: :"phx-selection-change",
    viewport: :"phx-viewport-change",
    caret: :"phx-geometry-change",
    geometry: :"phx-range-geometry-change",
    hit: :"phx-hit-test"
  ]

  # The same to an author, and another name to the native side: what is dropped on a
  # `UI.drop_target` are files, and a button copies the text it was given.
  @other_names [
    ui_drop_target: [drag_over: :"phx-drag-move", drop: :"phx-drop"],
    ui_button: [copy: :"phx-clipboard-write"]
  ]

  # Nobody writes the first byte in a name by accident.
  @prefix <<0, "hob-tag:">>
  # Of a `:change` that brings the name of what was chosen, and not what was typed or a number.
  @choice_prefix <<0, "hob-choice:">>
  @choosing [
    :ui_select,
    :ui_combobox,
    :ui_radio_group,
    :ui_tabs,
    :ui_accordion,
    :ui_virtual_list,
    :ui_data_table,
    :ui_tree,
    :ui_code_viewer
  ]
  # These always do.
  @with_name [:select, :activate, :toggle, :cell_change, :sort, :link]

  @attributes for {kind, name} <- @events ++ Enum.flat_map(@other_names, &elem(&1, 1)),
                  do: {kind, :"on_#{kind}", name}
  @names Enum.map(@attributes, fn {_kind, on, name} -> {on, name} end)
  @by_on Map.new(@events, fn {kind, name} -> {:"on_#{kind}", name} end)
  @by_on_other Map.new(@other_names, fn {type, events} ->
                 {type, Map.new(events, fn {kind, name} -> {:"on_#{kind}", name} end)}
               end)
  @by_name Map.new(@names, fn {on, name} -> {name, on} end)
  @kinds Map.new(
           Enum.flat_map(@attributes, fn {kind, on, name} -> [{on, kind}, {name, kind}] end)
         )

  # These bring a map of facts, `{:click, tag, info}`. The others bring what was entered or chosen.
  @with_info [
    :click,
    :confirm,
    :focus,
    :blur,
    :range,
    :pointer,
    :bounds,
    :scroll,
    :keydown,
    :keyup,
    :drag_start,
    :drag_over,
    :drag_end,
    :drop,
    :drag_enter,
    :drag_leave,
    :copy,
    :paste,
    :transaction,
    :selection,
    :viewport,
    :caret,
    :geometry,
    :hit
  ]

  @type kind :: atom()

  @doc "The attributes that take a tag, with each native name one can stand for."
  @spec names() :: keyword(atom())
  def names, do: @names

  @doc "What the events are called in `c:Hob.Window.handle_info/2`: `:click`, `:submit`."
  @spec kinds() :: [kind()]
  def kinds, do: Keyword.keys(@events)

  @doc "Whether an event of this kind brings a map of facts about it, and not a value."
  @spec info?(kind()) :: boolean()
  def info?(kind), do: kind in @with_info

  @doc """
  The native name an attribute stands for on an element of this type: `:"phx-click"` for `:on_click`.
  `nil` for any other.
  """
  @spec native_name(atom(), atom()) :: atom() | nil
  def native_name(on, type), do: @by_on_other[type][on] || @by_on[on]

  @doc "The attribute that stands for a native name: `:on_click` for `:\"phx-click\"`, or `nil`."
  @spec attribute(atom()) :: atom() | nil
  def attribute(name), do: @by_name[name]

  @doc "Whether an element's attributes have the event `name`, as a tag or by its native name."
  @spec bound?(map(), atom()) :: boolean()
  def bound?(attrs, name), do: attrs[name] != nil or attrs[attribute(name)] != nil

  @doc "Whether an attribute's name is that of an event: `on_click`, `phx-scroll`."
  @spec event?(atom()) :: boolean()
  def event?(name), do: String.starts_with?(Atom.to_string(name), ["on_", "phx-"])

  @doc "The string that stands for `tag` in an event of this kind."
  @spec encode(kind(), term()) :: String.t()
  def encode(kind, tag), do: @prefix <> Base.encode64(:erlang.term_to_binary({kind, tag}))

  @doc "The kind and the tag that a string of `encode/2` stands for."
  @spec decode(String.t()) :: {kind(), term()}
  def decode(@prefix <> encoded), do: term(encoded)
  def decode(@choice_prefix <> encoded), do: term(encoded)

  defp term(encoded), do: encoded |> Base.decode64!() |> :erlang.binary_to_term([:safe])

  @doc """
  Whether the event of this kind and string brings the names of elements or choices (`Hob.Element.Name`).
  The string says it of a `:change`, since only the element knows.
  """
  @spec brings_names?(kind(), String.t()) :: boolean()
  def brings_names?(kind, event),
    do: kind in @with_name or String.starts_with?(event, @choice_prefix)

  @doc """
  Puts the tags of an element's attributes where the native side looks for events. A native name's
  own string is a tag too: `phx-click="save"` arrives as `{:click, "save", info}`. Raises
  `Hob.Element.RefusedError` for an element that has both.
  """
  @spec put_names(keyword(), atom()) :: keyword()
  def put_names(attrs, type) do
    Enum.flat_map(attrs, fn {name, value} = attr ->
      kind = @kinds[name]

      cond do
        kind == nil -> [attr]
        value == nil -> []
        true -> [{put_name(attrs, name, type), encode(kind, value, type)}]
      end
    end)
  end

  defp encode(:change, tag, type) when type in @choosing do
    @prefix <> encoded = encode(:change, tag)
    @choice_prefix <> encoded
  end

  defp encode(kind, tag, _type), do: encode(kind, tag)

  defp put_name(attrs, on, type) do
    name = native_name(on, type) || on

    if name != on and attrs[name] != nil,
      do: raise(RefusedError, "an element has both #{on} and #{name}; give it one")

    name
  end
end

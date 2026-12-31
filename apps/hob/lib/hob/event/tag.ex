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
    keyup: :"phx-keyup"
  ]

  # Nobody writes the first byte in a name by accident.
  @prefix <<0, "hob-tag:">>

  @attributes Enum.map(@events, fn {kind, name} -> {kind, :"on_#{kind}", name} end)
  @names Enum.map(@attributes, fn {_kind, on, name} -> {on, name} end)
  @by_on Map.new(@names)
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
    :keyup
  ]

  @type kind :: atom()

  @doc "The attributes that take a tag, and the native name each stands for."
  @spec names() :: keyword(atom())
  def names, do: @names

  @doc "What the events are called in `c:Hob.Window.handle_info/2`: `:click`, `:submit`."
  @spec kinds() :: [kind()]
  def kinds, do: Keyword.keys(@events)

  @doc "Whether an event of this kind brings a map of facts about it, and not a value."
  @spec info?(kind()) :: boolean()
  def info?(kind), do: kind in @with_info

  @doc "The native name an attribute stands for: `:\"phx-click\"` for `:on_click`. `nil` for any other."
  @spec native_name(atom()) :: atom() | nil
  def native_name(on), do: @by_on[on]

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
  def decode(@prefix <> encoded),
    do: encoded |> Base.decode64!() |> :erlang.binary_to_term([:safe])

  @doc """
  Puts the tags of an element's attributes where the native side looks for events. A native name's
  own string is a tag too: `phx-click="save"` arrives as `{:click, "save", info}`. Raises
  `Hob.Element.RefusedError` for an element that has both.
  """
  @spec put_names(keyword()) :: keyword()
  def put_names(attrs) do
    Enum.flat_map(attrs, fn {name, value} = attr ->
      case @kinds do
        %{^name => _kind} when value == nil -> []
        %{^name => kind} -> [{put_name(attrs, name), encode(kind, value)}]
        _no_event -> [attr]
      end
    end)
  end

  defp put_name(attrs, on) do
    name = native_name(on) || on

    if name != on and attrs[name] != nil,
      do: raise(RefusedError, "an element has both #{on} and #{name}; give it one")

    name
  end
end

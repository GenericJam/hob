defmodule Hob.Element.Name do
  @moduledoc """
  Lets any bytes be an ID in a `Hob.Window`: the name of a file is a natural `id`, `drag_id` or `value`
  of a choice, and on Linux it needn't be UTF-8.

  The native side, screen readers and the inspector take only text. So such a name travels as a text
  that a person can read, `\\x:caf\\xE9.jpg`, and comes back as the bytes it was. An ordinary one
  travels as it is. One that begins with `\\x:` itself is written that way too, so no two names meet.

  Only a name is turned back, and never what somebody typed: `Hob.Event.Tag` knows which events bring
  one.

  A control without an `id` gets one from hob (`Hob.Template.OwnId`), which begins with `\\h:`. An ordinary
  name that begins so is written as one with odd bytes, so these never meet either.
  """

  alias Hob.Event.Tag
  alias Hob.ShownText

  @marker "\\x:"
  # An id that hob made, as it travels, and on its way there. As for a tag, nobody writes the first byte by
  # accident.
  @own "\\h:"
  @own_prefix <<0, "hob-id:">>

  # Of these the `value` is the name of a choice, and not a text.
  @choices [:ui_dropdown_menu_item, :ui_select, :ui_combobox, :ui_radio_group, :ui_tabs]
  @ids Hob.Schema.id_attributes()

  @doc "The elements whose `value` is the name of a choice."
  @spec choices() :: [atom()]
  def choices, do: @choices

  @doc "The text a name travels as."
  @spec encode(binary()) :: String.t()
  def encode(@own_prefix <> own), do: @own <> own

  def encode(<<mark::binary-size(3), _rest::binary>> = name) when mark in [@marker, @own],
    do: @marker <> escape(name, "")

  def encode(name), do: readable(name)

  @doc "An id that hob makes, for an element that has none."
  @spec own(String.t()) :: binary()
  def own(text), do: @own_prefix <> text

  @doc "Whether an id as it travels is one that hob made."
  @spec own?(term()) :: boolean()
  def own?(@own <> _rest), do: true
  def own?(_name), do: false

  @doc """
  The same for what a test or a tool is looking for. It can have the name, or the text that stands for it.
  """
  @spec readable(binary()) :: String.t()
  def readable(name), do: if(ShownText.plain?(name), do: name, else: @marker <> escape(name, ""))

  @doc "The name that a text of `encode/1` stands for."
  @spec decode(String.t()) :: binary()
  def decode(@marker <> escaped), do: unescape(escaped, "")
  def decode(name), do: name

  defp escape(<<?\\, rest::binary>>, done), do: escape(rest, done <> "\\\\")

  defp escape(<<char::utf8, rest::binary>>, done) when char != 0,
    do: escape(rest, <<done::binary, char::utf8>>)

  defp escape(<<byte, rest::binary>>, done),
    do: escape(rest, done <> "\\x" <> Base.encode16(<<byte>>))

  defp escape(<<>>, done), do: done

  defp unescape("\\x" <> <<hex::binary-size(2), rest::binary>>, done),
    do: unescape(rest, done <> Base.decode16!(hex))

  defp unescape("\\\\" <> rest, done), do: unescape(rest, done <> "\\")
  defp unescape(<<byte, rest::binary>>, done), do: unescape(rest, <<done::binary, byte>>)
  defp unescape(<<>>, done), do: done

  # ── In an element ─────────────────────────────────────────────────────────

  @doc """
  An element's attributes with every name as it travels. Those of an extension's control stay, and
  `Hob.Element` refuses what isn't text: hob can't know whether its events bring a name.
  """
  @spec put(keyword(), atom()) :: keyword()
  def put(attrs, type) do
    named = map(attrs, type, &encode/1)
    if named == attrs or extension?(type), do: own_id(attrs), else: named
  end

  # What hob made is text, also for an extension.
  defp own_id(attrs) do
    case attrs[:id] do
      @own_prefix <> _own = id -> Keyword.put(attrs, :id, encode(id))
      _given -> attrs
    end
  end

  @doc "The same attributes with the names their author gave."
  @spec take(map(), atom()) :: map()
  def take(attrs, type), do: attrs |> map(type, &decode/1) |> Map.new()

  @doc "What an event called `event` brings, with the names their author gave."
  @spec given(Tag.kind(), String.t(), term()) :: term()
  def given(kind, event, value) do
    cond do
      Tag.brings_names?(kind, event) -> each(value, &decode/1)
      match?(%{drag_id: _id}, value) -> %{value | drag_id: decode(value.drag_id)}
      true -> value
    end
  end

  defp map(attrs, type, fun),
    do: Enum.map(attrs, fn {key, value} -> {key, names(key, value, type, fun)} end)

  defp names(key, value, _type, fun) when key in @ids, do: each(value, fun)
  defp names(:value, value, type, fun) when type in @choices, do: each(value, fun)

  defp names(:options, options, type, fun) when type in @choices,
    do: members(options, &option(&1, fun))

  defp names(:runs, runs, :ui_rich_text, fun), do: members(runs, &link(&1, fun))
  defp names(_key, value, _type, _fun), do: value

  defp option(%{value: value} = option, fun), do: %{option | value: each(value, fun)}
  defp option(option, _fun), do: option

  defp link(%{link: link} = run, fun), do: %{run | link: each(link, fun)}
  defp link(run, _fun), do: run

  defp each(values, fun) when is_list(values), do: Enum.map(values, &each(&1, fun))
  defp each(value, fun) when is_binary(value), do: fun.(value)
  defp each(value, _fun), do: value

  defp members(list, fun) when is_list(list), do: Enum.map(list, fun)
  defp members(other, _fun), do: other

  defp extension?(type),
    do: Enum.any?(Hob.Schema.components(), &(&1.tag == type and &1.extension != nil))
end

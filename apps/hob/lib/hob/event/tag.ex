defmodule Hob.Event.Tag do
  @moduledoc """
  Takes the tags of `on_click` and `on_change` to the native side and back.

  A tag is any term, and comes back as it was in `{:click, tag, info}` and
  `{:change, tag, value}`. The native side only knows events by a string, which is what
  `phx-click="save"` gives it. So a tag travels as a string that has the whole term in it. The
  native side keeps no table of tags, and an event still finds its tag when the tree it came from
  has been replaced.

  `nil` is not a tag: `on_click={nil}` is an element nobody can click.
  """

  @prefix "hob-tag:"
  @names [on_click: :"phx-click", on_change: :"phx-change"]

  @doc "The string that stands for `tag`."
  @spec encode(term()) :: String.t()
  def encode(tag), do: @prefix <> Base.encode64(:erlang.term_to_binary(tag))

  @doc """
  The tag that `name` stands for. Any other string is its own tag, so `phx-click="save"` in a
  `Hob.Window` arrives as `{:click, "save", info}`.
  """
  @spec decode(String.t()) :: term()
  def decode(@prefix <> encoded),
    do: encoded |> Base.decode64!() |> :erlang.binary_to_term([:safe])

  def decode(name), do: name

  @doc """
  Puts the tags of an element's attributes where the native side looks for events: those named in
  `events`, by default both. Raises `ArgumentError` if one is there already.
  """
  @spec put_names(attrs, [atom()]) :: attrs when attrs: map() | keyword()
  def put_names(attrs, events \\ Keyword.values(@names)) do
    Enum.reduce(@names, attrs, fn {on, name}, attrs ->
      if name in events, do: put_name(attrs, on, name), else: attrs
    end)
  end

  defp put_name(attrs, on, name) do
    case Access.pop(attrs, on) do
      {nil, attrs} ->
        attrs

      {tag, attrs} ->
        {given, attrs} = Access.get_and_update(attrs, name, &{&1, encode(tag)})
        if given, do: raise(ArgumentError, "an element has both #{on} and #{name}; give it one")
        attrs
    end
  end
end

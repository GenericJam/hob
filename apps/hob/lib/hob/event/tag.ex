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

  # Nobody writes the first byte in a name by accident.
  @prefix <<0, "hob-tag:">>
  @names [on_click: :"phx-click", on_change: :"phx-change"]

  @doc "The attributes that take a tag, and the event each stands for."
  @spec names() :: keyword(atom())
  def names, do: @names

  @doc "Whether an attribute's name is that of an event: `on_click`, `phx-scroll`."
  @spec event?(atom()) :: boolean()
  def event?(name), do: String.starts_with?(Atom.to_string(name), ["on_", "phx-"])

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
  Puts the tags of an element's attributes where the native side looks for events. Raises
  `Hob.Element.RefusedError` if one is there already.
  """
  @spec put_names(attrs) :: attrs when attrs: map() | keyword()
  def put_names(attrs) do
    Enum.reduce(@names, attrs, fn {on, name}, attrs ->
      case Access.pop(attrs, on) do
        {nil, attrs} -> attrs
        {tag, attrs} -> put_name(attrs, on, name, encode(tag))
      end
    end)
  end

  defp put_name(attrs, on, name, encoded) do
    {given, attrs} = Access.get_and_update(attrs, name, &{&1, encoded})

    if given,
      do: raise(Hob.Element.RefusedError, "an element has both #{on} and #{name}; give it one")

    attrs
  end
end

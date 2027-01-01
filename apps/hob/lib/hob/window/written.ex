defmodule Hob.Window.Written do
  @moduledoc """
  The tree of a window as its author wrote it, for tools and tests.

  `Hob.Window.Tree` makes the one the native side takes. Every event has a string there, with the
  tag inside. Here it is `on_click: :save` again, also if the template says `phx-click="save"`:
  the window hears both the same way. An image is the `Hob.Picture` or `Hob.ResourceRef` it was given, and
  an icon has its name without what is drawn.
  """

  alias Hob.Event.Tag
  alias Hob.Picture
  alias Hob.ResourceRef

  @names Tag.names() |> Keyword.values() |> Enum.uniq()
  @written Map.new(@names, &{&1, Tag.attribute(&1)})

  @doc "Anything but an encoded element is left alone."
  @spec tree(term()) :: term()
  def tree(%{type: _type, attrs: attrs, children: children} = node) when is_map(attrs) do
    %{
      node
      | attrs: attrs |> Map.delete(:drawing) |> Map.new(&attribute/1),
        children: Enum.map(children, &tree/1)
    }
  end

  def tree(other), do: other

  @doc """
  The same with the names the native side reads, which are those `Hob.Inspector` knows:
  `"phx-click": :save`.
  """
  @spec tags(term()) :: term()
  def tags(%{type: _type, attrs: attrs, children: children} = node) when is_map(attrs) do
    attrs =
      Enum.reduce(@names, attrs, fn name, attrs ->
        case attrs do
          %{^name => value} when is_binary(value) -> %{attrs | name => tag(value)}
          _none -> attrs
        end
      end)

    %{node | attrs: attrs, children: Enum.map(children, &tags/1)}
  end

  def tags(other), do: other

  defp attribute({name, value}) when is_binary(value) do
    case @written do
      %{^name => on} -> {on, tag(value)}
      _other -> {name, value}
    end
  end

  defp attribute({name, %{__type__: :picture} = picture}),
    do: {name, Picture.from_payload(picture)}

  defp attribute({name, %{__type__: :resource_ref, id: id, type: type}}),
    do: {name, ResourceRef.new(id, type)}

  defp attribute(attribute), do: attribute

  defp tag(value) do
    {_kind, tag} = Tag.decode(value)
    tag
  end
end

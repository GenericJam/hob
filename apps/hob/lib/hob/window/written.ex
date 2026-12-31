defmodule Hob.Window.Written do
  @moduledoc """
  The tree of a window as its author wrote it, for tools and tests.

  `Hob.Window.Tree` makes the one the native side takes. Every event has a string there, with the
  tag inside. Here it is `on_click: :save` again, also if the template says `phx-click="save"`:
  the window hears both the same way.
  """

  alias Hob.Event.Tag

  @written Map.new(Tag.names(), fn {on, name} -> {name, on} end)

  @doc "Anything but an encoded element is left alone."
  @spec tree(term()) :: term()
  def tree(%{type: _type, attrs: attrs, children: children} = node) when is_map(attrs) do
    %{node | attrs: Map.new(attrs, &attribute/1), children: Enum.map(children, &tree/1)}
  end

  def tree(other), do: other

  defp attribute({name, value}) when is_binary(value) do
    case @written do
      %{^name => on} -> {on, Tag.decode(value)}
      _other -> {name, value}
    end
  end

  defp attribute(attribute), do: attribute
end

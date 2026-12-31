defmodule Hob.Window.Tree do
  @moduledoc """
  Makes of what `c:Hob.Window.render/1` returned the plain maps the native side takes.

  It is done as part of rendering, so that a tree with a mistake in it, such as an ID used twice,
  is treated like a `render/1` that raised.
  """

  alias Hob.Element

  @heard ["on_click", "on_change", "phx-click", "phx-change"]

  @doc """
  Anything but a `Hob.Element` is left alone. Raises `ArgumentError` for an element the native
  side can't show, or one that waits for an event `Hob.Native` doesn't have: it would never come.
  """
  @spec encode(term()) :: term()
  def encode(%Element{} = root) do
    :ok = check_events!(root)
    Element.to_payload(root)
  end

  def encode(tree), do: tree

  defp check_events!(%Element{type: type, attrs: attrs, children: children}) do
    for {name, value} when value != nil <- attrs, unheard?(Atom.to_string(name)) do
      raise ArgumentError,
            "#{name} on a #{type}: a Hob.Window hears of on_click and on_change only"
    end

    Enum.each(children, &check_events!/1)
  end

  defp check_events!(_text), do: :ok

  defp unheard?("phx-" <> _event = name), do: name not in @heard
  defp unheard?("on_" <> _event = name), do: name not in @heard
  defp unheard?(_attribute), do: false
end

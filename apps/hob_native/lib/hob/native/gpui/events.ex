defmodule Hob.Native.GPUI.Events do
  @moduledoc """
  Makes the events of `t:Hob.Native.event/0` of what the native side queues.

  The native side has one shape for its events, the maps `Hob.Runtime` takes. This is the only
  place that knows both.
  """

  alias Hob.Event.Tag
  alias Hob.Native.GPUI.Gaps

  @doc "The events of a window, oldest first. Runs in the window's process."
  @spec from_native([map()]) :: [Hob.Native.event()]
  def from_native(events), do: Enum.flat_map(events, &event/1)

  # ── From an element ───────────────────────────────────────────────────────

  # The tag knows what kind of event it is for. The native type doesn't always: a row that is
  # opened or a branch that is unfolded comes as a change, Enter in a dialog as a click.
  defp event(%{event: name} = native) do
    {kind, tag} = Tag.decode(name)
    [{kind, tag, value(kind, native)}]
  end

  # ── About the window ──────────────────────────────────────────────────────

  defp event(%{type: :window_close_request}), do: [{:window, :close_request}]

  # ── Any other ─────────────────────────────────────────────────────────────

  # A tree that asks for another is refused (`Hob.Window.Tree`), so none should come.
  defp event(%{type: type}) do
    Gaps.warn_of_event(type)
    []
  end

  # ── Values ────────────────────────────────────────────────────────────────

  defp value(:click, native), do: Map.get(native, :value, %{modifiers: []})
  defp value(kind, native), do: if(Tag.info?(kind), do: %{}, else: native[:value])
end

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

  defp event(%{type: :click, event: name} = click),
    do: [{:click, Tag.decode(name), Map.get(click, :value, %{modifiers: []})}]

  defp event(%{type: :command, event: name} = command),
    do: [{:click, Tag.decode(name), Map.merge(%{modifiers: []}, command[:value] || %{})}]

  defp event(%{type: :change, event: name} = change),
    do: [{:change, Tag.decode(name), change[:value]}]

  # ── About the window ──────────────────────────────────────────────────────

  defp event(%{type: :window_close_request}), do: [{:window, :close_request}]

  # ── Any other ─────────────────────────────────────────────────────────────

  # A tree that asks for another is refused (`Hob.Window.Tree`), so none should come.
  defp event(%{type: type}) do
    Gaps.warn_of_event(type)
    []
  end
end

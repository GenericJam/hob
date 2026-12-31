defmodule Hob.Native.GPUI.Events do
  @moduledoc """
  Makes the events of `t:Hob.Native.event/0` of what the native side queues.

  The native side has one shape for its events, the maps `Hob.Runtime` takes. This is the only
  place that knows both.
  """

  require Logger

  alias Hob.Event.Tag
  alias Hob.Native.GPUI.Gaps

  @doc "The events of a window, oldest first. Runs in the window's process."
  @spec from_native([map()]) :: [Hob.Native.event()]
  def from_native(events), do: Enum.flat_map(events, &event/1)

  # ── From an element ───────────────────────────────────────────────────────

  defp event(%{type: :click, event: name} = click),
    do: [{:click, Tag.decode(name), Map.get(click, :value, %{modifiers: []})}]

  defp event(%{type: :change, event: name} = change),
    do: [{:change, Tag.decode(name), change[:value]}]

  # ── About the window ──────────────────────────────────────────────────────

  defp event(%{type: :window_close_request}), do: [{:window, :close_request}]
  defp event(%{type: :ui_scale, value: scale}), do: [{:window, :ui_scale, scale}]

  # ── Pictures ──────────────────────────────────────────────────────────────

  # The native side says it once for each window and name.
  defp event(%{type: :missing_resource, id: id}) do
    Logger.warning("[hob] window #{inspect(self())} shows a grey box: " <> missing(id))
    []
  end

  # ── Any other ─────────────────────────────────────────────────────────────

  # A tree that asks for another is refused (`Hob.Window.Tree`), so none should come.
  defp event(%{type: type}) do
    Gaps.warn_of_event(type)
    []
  end

  defp missing("#Hob.Picture<" <> _size = picture) do
    "the pixels of #{picture} aren't in this VM. A picture can't be sent to another node, or " <>
      "stored; send the file it was made of"
  end

  defp missing(name) do
    "no stream is called #{inspect(name)}. It shows as soon as one is (Hob.Stream.open/2). A " <>
      "picture has no name: show the Hob.Picture itself"
  end
end

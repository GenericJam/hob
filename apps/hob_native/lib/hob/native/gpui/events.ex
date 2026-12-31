defmodule Hob.Native.GPUI.Events do
  @moduledoc """
  Makes the events of `t:Hob.Native.event/0` of what the native side queues.

  The native side has one shape for its events, the maps `Hob.Runtime` takes. This is the only
  place that knows both.
  """

  alias Hob.Event.Tag
  alias Hob.Native.GPUI.Gaps

  # Each says how things are now, so an older one that is still waiting says nothing more.
  @states [:range, :bounds, :scroll]

  @doc """
  The events of a window, oldest first. Runs in the window's process.

  Of a range, a place and a scroll position only the newest for each tag is there. A window that
  takes long to load rows would otherwise load all those that were scrolled past.
  """
  @spec from_native([map()]) :: [Hob.Native.event()]
  def from_native(events), do: events |> Enum.flat_map(&event/1) |> newest_states()

  defp newest_states(events) do
    {events, _seen} =
      events
      |> Enum.reverse()
      |> Enum.reduce({[], MapSet.new()}, fn event, {later, seen} ->
        state = with {kind, tag, _info} when kind in @states <- event, do: {kind, tag}

        cond do
          state == event -> {[event | later], seen}
          state in seen -> {later, seen}
          true -> {[event | later], MapSet.put(seen, state)}
        end
      end)

    events
  end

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
  defp value(kind, _native) when kind in [:confirm, :focus, :blur], do: %{}
  defp value(:bounds, native), do: Map.take(native.value, [:x, :y, :width, :height])

  defp value(:pointer, %{value: [phase, x, y, width, height]}) do
    phase = elem({:down, :move, :up}, trunc(phase))
    %{phase: phase, x: x, y: y, width: width, height: height}
  end

  defp value(kind, native) when kind in [:keydown, :keyup], do: %{key: native[:value]}
  defp value(_kind, native), do: native[:value]
end

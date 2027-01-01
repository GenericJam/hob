defmodule Hob.Native.GPUI.Events do
  @moduledoc """
  Makes the events of `t:Hob.Native.event/0` of what the native side queues.

  The native side has one shape for its events, the maps `Hob.Runtime` takes. This is the only
  place that knows both.
  """

  require Logger

  alias Hob.Element.Name
  alias Hob.Event.Tag
  alias Hob.Event.Value
  alias Hob.Native.GPUI.Gaps
  alias Hob.Native.GPUI.TextEvents
  alias Hob.Native.RefusedTransfer

  # Each says how things are now, so an older one that is still waiting says nothing more.
  @states [:range, :bounds, :scroll, :selection, :viewport, :caret, :geometry]
  @of_text TextEvents.kinds()

  @doc """
  The events of a window, oldest first. Runs in the window's process.

  Of a range, a selection, a place and a scroll position only the newest for each tag is there. A window that
  takes long to load rows would otherwise load all those that were scrolled past.
  """
  @spec from_native([map()]) :: [Hob.Native.drained()]
  def from_native(events) do
    Enum.each(events, &RefusedTransfer.log/1)
    events |> Enum.flat_map(&event/1) |> newest_states()
  end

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

  # A shortcut is a click too.
  defp event(%{type: :command, event: name} = command) do
    {:click, tag} = Tag.decode(name)
    [{:click, tag, Map.merge(%{modifiers: []}, command[:value] || %{})}]
  end

  # The tag knows what kind of event it is for. The native type doesn't always: a row that is
  # opened or a branch that is unfolded comes as a change, Enter in a dialog as a click.
  defp event(%{event: name} = native) do
    {kind, tag} = Tag.decode(name)
    event = {kind, tag, Name.given(kind, name, value(kind, native))}
    [if(native[:masked] == true, do: {:masked, event}, else: event)]
  end

  # ── About the window ──────────────────────────────────────────────────────

  defp event(%{type: :window_close_request}), do: [{:window, :close_request}]
  defp event(%{type: :ui_scale, value: scale}), do: [{:window, :ui_scale, scale}]

  # ── Pictures ──────────────────────────────────────────────────────────────

  # The native side says it once for each window and name.
  defp event(%{type: :missing_resource, id: id}) do
    Logger.warning("[hob] window #{inspect(self())} shows a grey box: " <> missing(id))
    []
  end

  defp event(%{type: :window_appearance, value: appearance}),
    do: [{:window, :appearance, appearance}]

  defp event(%{type: :window_state, value: state}),
    do: [{:window, :state, Map.take(state, [:minimized, :maximized, :fullscreen, :scale])}]

  defp event(%{type: :window_place, value: place}),
    do: [{:window, :place, struct!(Hob.WindowPlacement, place)}]

  defp event(%{type: :content_overflow, value: excess}), do: [{:window, :overflow, excess}]
  defp event(%{type: :focus_missed, id: id}), do: [{:window, :focus_missed, id}]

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

  # ── Values ────────────────────────────────────────────────────────────────

  defp value(:click, native), do: Map.get(native, :value, %{modifiers: []})
  defp value(kind, _native) when kind in [:confirm, :focus, :blur], do: %{}
  defp value(:bounds, native), do: Map.take(native.value, [:x, :y, :width, :height])

  defp value(:pointer, %{value: [phase, x, y, width, height]}) do
    {:down, :move, :up} |> elem(trunc(phase)) |> Value.pointer({x, y}, {width, height})
  end

  defp value(kind, native) when kind in [:keydown, :keyup], do: %{key: native[:value]}

  defp value(kind, %{value: [drag_id]}) when kind in [:drag_start, :drag_end],
    do: %{drag_id: drag_id}

  # Something of the window's own, over an element or dropped on it.
  defp value(kind, %{value: [drag_id, _target_id, side]}) when kind in [:drag_over, :drop],
    do: %{drag_id: drag_id, side: if(side == "before", do: :before, else: :after)}

  # Files of another program.
  defp value(kind, %{value: value}) when kind in [:drag_enter, :drag_over, :drag_leave, :drop] do
    place = Map.take(value, [:x, :y])

    case value.payload do
      nil -> place
      %{refused: nil, external_paths: paths} -> Map.put(place, :paths, paths)
      %{refused: reason} -> Map.put(place, :refused, reason)
    end
  end

  defp value(:copy, _native), do: %{}

  defp value(:paste, %{value: %{refused: nil} = value}),
    do: %{text: value.text, paths: value.external_paths}

  defp value(:paste, %{value: %{refused: reason}}), do: %{refused: reason}

  defp value(:file, %{value: value}) do
    case value do
      %{status: :selected, name: name, data: data} -> {:ok, %{name: name, data: data}}
      %{status: :cancelled} -> :cancelled
      %{status: :error, reason: reason} -> {:error, reason}
    end
  end

  defp value(kind, native) when kind in @of_text, do: TextEvents.info(kind, native)
  defp value(_kind, native), do: native[:value]
end

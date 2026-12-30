Code.require_file("../support/generators.ex", __DIR__)

defmodule GPUI.EventPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.Event
  alias GPUI.TestSupport.Generators
  alias GPUI.Transfer.Event, as: TransferEvent

  # A remote event is normalized by the server and again by the session it is for.
  property "any event is refused with an error, or normalizes to an event that stays as it is" do
    check all event <- frequency([{9, Generators.event()}, {1, Generators.wire_term()}]) do
      case Event.normalize(event) do
        {:ok, normalized} ->
          assert Event.normalize(normalized) == {:ok, normalized}
          assert Event.normalize(wire_form(normalized)) == {:ok, normalized}

        {:error, _reason} ->
          :ok
      end
    end
  end

  test "a clipboard event can be normalized twice" do
    event = %{type: :clipboard, window_id: 1, event: "paste", value: %{text: "hi"}}

    assert {:ok, normalized} = Event.normalize(event)
    assert Event.normalize(normalized) == {:ok, normalized}
  end

  test "a transfer payload with an unknown field is refused" do
    value = %{
      session_id: 1,
      target_id: "zone",
      x: 0,
      y: 0,
      coordinate_space: "template_points",
      payload: %{bogus: 1}
    }

    assert {:error, {:invalid_transfer_event, _message}} =
             Event.normalize(%{type: :drop, window_id: 1, event: "dropped", value: value})

    assert {:error, {:invalid_event, :value}} =
             Event.normalize(%{type: :clipboard, window_id: 1, event: "p", value: %{bogus: 1}})
  end

  test "a drag event without a value is refused" do
    for type <- [:drag_enter, :drag_move, :drag_leave, :drop] do
      assert Event.normalize(%{type: type, window_id: 1, event: "e"}) ==
               {:error, {:invalid_event, :value}}
    end
  end

  test "an improper list is refused" do
    for {type, value} <- [
          change: ["a" | "b"],
          click: %{modifiers: [:alt | :shift]},
          clipboard: %{external_paths: ["/a" | "/b"]}
        ] do
      assert {:error, {:invalid_event, :value}} =
               Event.normalize(%{type: type, window_id: 1, event: "e", value: value})
    end
  end

  # What a remote display sends for a normalized event.
  defp wire_form(%{value: %TransferEvent{} = value} = event),
    do: %{event | value: TransferEvent.to_payload(value)}

  defp wire_form(event), do: event
end

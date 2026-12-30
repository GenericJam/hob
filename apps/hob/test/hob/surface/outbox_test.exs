defmodule Hob.Surface.OutboxTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Surface.Outbox
  alias Hob.TestSupport.SurfaceGenerators, as: Gen

  defp put_all(events) do
    Enum.reduce(events, Outbox.new(1_000), fn event, outbox ->
      {:ok, outbox} = Outbox.put(outbox, event)
      outbox
    end)
  end

  defp kept(events), do: events |> put_all() |> Outbox.take() |> elem(0)
  defp move(x), do: {:pointer, %{phase: :move, x: x, y: 0, button: nil, modifiers: []}}
  defp press(x), do: {:pointer, %{phase: :down, x: x, y: 0, button: :left, modifiers: []}}

  test "moves become the last one, but not across a press" do
    assert kept([move(1), move(2), press(2), move(3), move(4)]) == [move(2), press(2), move(4)]
  end

  test "messages are limited in bytes, and there is room again once they are taken" do
    {:ok, outbox} = Outbox.put(Outbox.new(10), {:message, "123456"})
    assert Outbox.put(outbox, {:message, "12345"}) == :full
    assert {:ok, outbox} = Outbox.put(outbox, {:message, "1234"})
    assert {[{:message, "123456"}, {:message, "1234"}], outbox} = Outbox.take(outbox)
    assert {:ok, _outbox} = Outbox.put(outbox, {:message, "12345"})
  end

  test "a thousand presses are the most, and the size still gets in" do
    outbox = put_all(Enum.map(1..1_000, &press/1))
    assert Outbox.put(outbox, press(0)) == :full
    assert Outbox.put(outbox, {:message, "1"}) == :full
    assert {:ok, outbox} = Outbox.put(outbox, {:theme, :dark})
    assert {:ok, outbox} = Outbox.put(outbox, {:theme, :light})
    assert Enum.count(outbox.events) == 1_001
  end

  property "the program ends up in the same place as if it had been told everything" do
    check all(events <- list_of(Gen.event(), max_length: 60)) do
      kept = kept(events)

      # The last of each kind, every press and key in order, and as far turned.
      for kind <- [:resize, :visible, :theme, :focus] do
        assert List.keyfind(Enum.reverse(kept), kind, 0) ==
                 List.keyfind(Enum.reverse(events), kind, 0)

        assert Enum.count(kept, &(elem(&1, 0) == kind)) <= 1
      end

      assert Enum.filter(kept, &discrete?/1) == Enum.filter(events, &discrete?/1)
      assert turned(kept) == turned(events)
      assert List.last(moves(kept)) == List.last(moves(events))
    end
  end

  defp discrete?({:key, _}), do: true
  defp discrete?({:pointer, %{phase: phase}}), do: phase != :move
  defp discrete?(_event), do: false

  defp moves(events), do: for({:pointer, %{phase: :move}} = move <- events, do: move)

  defp turned(events) do
    for {:wheel, turn} <- events, reduce: %{} do
      sums ->
        Map.update(sums, turn.modifiers, {turn.dx, turn.dy}, fn {x, y} ->
          {x + turn.dx, y + turn.dy}
        end)
    end
  end
end

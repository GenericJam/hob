defmodule Hob.Native.PlaceWithBorderE2ETest do
  # Where the inspector says an element is: with its border, as `getBoundingClientRect` in a browser.
  # It is measured by a child that fills the element, and a child is laid out inside the border (#149).
  use ExUnit.Case, async: false

  import Hob.TestSupport.Desktop.HeadlessProcess, only: [request!: 2, request!: 3]

  alias Hob.TestSupport.Desktop.HeadlessProcess

  @moduletag :e2e
  @moduletag :tmp_dir
  @moduletag timeout: 240_000

  test "the border is part of an element's place", %{tmp_dir: tmp} do
    title = "Hob Borders E2E #{System.unique_integer([:positive])}"
    wire = HeadlessProcess.start!(title, tmp, app: "borders_app.exs")
    request!(wire, "settle")

    for {id, top} <- [all: 10, below: 60, cut: 110, scrolls: 160, hovered: 210, pressed: 260] do
      assert {id, place(wire, id)} == {id, {10, top, 100, 40}}
    end

    # What fills an element with a border is inside it.
    assert place(wire, :inside) == {12, 12, 96, 36}
    assert place(wire, :control) == {12, 312, 96, 36}

    # Scrolled, the element is where it was.
    request!(wire, "scroll", %{"target" => "scrolls", "dy" => 50})
    assert place(wire, :scrolls) == {10, 160, 100, 40}

    # What a list shows of its rows is all there is inside its border.
    for {id, top} <- [list: 10, collection: 110] do
      assert {id, place(wire, id)} == {id, {120, top, 100, 90}}
      request!(wire, "scroll", %{"target" => "#{id}", "dy" => 50})
      assert {id, place(wire, id)} == {id, {120, top, 100, 90}}
    end

    # With the pointer on the border, it is on the element.
    request!(wire, "move", %{"target" => [11, 230]})
    request!(wire, "expect", %{"target" => "hovered", "interaction" => "hover"})
  end

  defp place(wire, id) do
    %{"x" => x, "y" => y, "width" => width, "height" => height} = element(wire, id)
    {round(x), round(y), round(width), round(height)}
  end

  defp element(wire, id) do
    assert [element] = request!(wire, "find", %{"query" => %{"test_id" => "#{id}"}})
    element
  end
end

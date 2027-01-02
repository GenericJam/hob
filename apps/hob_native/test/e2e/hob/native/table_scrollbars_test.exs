defmodule Hob.Native.TableScrollbarsE2ETest do
  # `scrollbar="always"` on a table that is both wider and longer than its view: a scrollbar at the bottom
  # as well, which the inspector names and can drag (#189).
  use ExUnit.Case, async: false

  import Hob.TestSupport.Desktop.HeadlessProcess, only: [request!: 2, request!: 3]

  alias Hob.TestSupport.Desktop.HeadlessProcess

  @moduletag :e2e
  @moduletag :tmp_dir
  @moduletag timeout: 240_000

  setup %{tmp_dir: tmp} do
    title = "Hob Table Scrollbars E2E #{System.unique_integer([:positive])}"
    wire = HeadlessProcess.start!(title, tmp, app: "table_scrollbars_app.exs")
    request!(wire, "settle")
    %{wire: wire}
  end

  test "the one at the bottom scrolls the columns and leaves the rows", %{wire: wire} do
    # 200 of 360 show, and 120 of 600 below the header, which ends at 40.
    assert %{
             "offset" => [+0.0, +0.0],
             "max" => [160.0, 480.0],
             "thumb" => [200.0, 46.0, 6.0, _height],
             "thumb_x" => [16.0, 150.0, width, 6.0]
           } = scroll(wire, "always")

    # To the end: it stops short of the corner, where the other one is.
    request!(wire, "drag", %{"from" => [20, 153], "to" => [400, 153]})
    request!(wire, "settle")

    assert %{"offset" => [160.0, +0.0], "thumb_x" => [x, 150.0, ^width, 6.0]} =
             scroll(wire, "always")

    assert_in_delta x + width, 210 - 10 - 6, 0.1

    # A press beside it goes back by a page, and picks no row that lies under it.
    request!(wire, "click", %{"target" => [18, 153]})
    request!(wire, "settle")
    assert %{"offset" => [back, +0.0]} = scroll(wire, "always")
    assert back < 160.0

    assert [%{"name" => "Picked"}] =
             request!(wire, "find", %{"query" => %{"test_id" => "picked"}})

    # The other one scrolls the rows and leaves the columns.
    request!(wire, "drag", %{"from" => [203, 50], "to" => [203, 400]})
    request!(wire, "settle")
    assert %{"offset" => [^back, 480.0]} = scroll(wire, "always")
  end

  test "without it, the one at the bottom is named while it shows", %{wire: wire} do
    # Whether it shows now is the system's setting. It does while somebody scrolls.
    request!(wire, "scroll", %{"target" => "none", "dx" => 40})

    assert %{"offset" => [40.0, +0.0], "thumb_x" => [x, y, width, height]} =
             scroll = scroll(wire, "none")

    refute scroll["thumb"]
    # In the last points of the table, which ends at 320, and a part of its width.
    assert y + height <= 320 and y > 300
    assert x > 10 and width > 60 and x + width < 210

    # It is where the inspector says.
    middle = [x + width / 2, y + height / 2]
    request!(wire, "drag", %{"from" => middle, "to" => [400, y + height / 2]})
    assert %{"offset" => [160.0, +0.0]} = scroll(wire, "none")
  end

  test "so is a code viewer's", %{wire: wire} do
    request!(wire, "scroll", %{"target" => "code", "dx" => 40})

    assert %{"offset" => [40.0, +0.0], "thumb_x" => [_x, y, _width, height]} =
             scroll(wire, "code")

    # It ends at 390.
    assert y + height <= 390 and y > 370
  end

  test "the wheel scrolls sideways over all of it, once it has", %{wire: wire} do
    for {id, y} <- [always: 100, none: 260, code: 360] do
      request!(wire, "scroll", %{"target" => [20, y], "dx" => 100})
      assert {id, [100.0, +0.0]} == {id, scroll(wire, "#{id}")["offset"]}
      # At the right, where the content came from.
      request!(wire, "scroll", %{"target" => [190, y], "dx" => -60})
      assert {id, [40.0, +0.0]} == {id, scroll(wire, "#{id}")["offset"]}
    end
  end

  defp scroll(wire, id) do
    assert [element] = request!(wire, "find", %{"query" => %{"test_id" => id}})
    element["scroll"]
  end
end

defmodule Hob.Windows.TextSurfaceE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Text.Buffer
  alias Hob.Text.CaretGeometry
  alias Hob.Text.Edit
  alias Hob.Text.Position
  alias Hob.Text.Range, as: TextRange
  alias Hob.Text.RangeGeometry
  alias Hob.Text.Selection
  alias Hob.Text.Transaction
  alias Hob.Text.Viewport

  @tag x11()
  test "an editor: edits, selection, and where things are", %{windows: windows} do
    {:ok, buffer} = Buffer.new("one two\nthree\n")
    {:ok, copy} = Buffer.new("one two\nthree\n")
    ranges = [TextRange.new(Position.new(0, 0), Position.new(0, 3))]

    view = fn assigns ->
      ~HOB"""
      <div id="page" class="flex flex-col w-full h-full bg-white text-black">
        <text_surface
          id="note"
          class="w-full h-[200px]"
          buffer={assigns.buffer}
          geometry_ranges={assigns.ranges}
          on_transaction={{:edit, 1}}
          on_selection={:selection}
          on_viewport={:viewport}
          on_caret={:caret}
          on_geometry={:geometry}
          on_hit={:hit}
          on_focus={:in}
          on_blur={:out}
        />
        <text_input id="other" value="" on_change={:other} />
      </div>
      """
    end

    live = live(windows, %{buffer: buffer, ranges: ranges}, view)

    assert_receive {:told, {:viewport, :viewport, %{viewport: %Viewport{} = seen, revision: _}}},
                   30_000

    assert seen.first_visible_row == 0

    assert_receive {:told, {:geometry, :geometry, %{ranges: [%RangeGeometry{} = place]}}}, 30_000
    assert place.range == hd(ranges)
    assert [%{width: width}] = place.rectangles
    assert width > 5

    click(live, "page", {300, 12})
    assert_receive {:told, {:focus, :in, %{}}}, 30_000

    assert_receive {:told, {:hit, :hit, %{position: %Position{line: 0} = hit, revision: _}}},
                   30_000

    assert hit.utf16_offset == 7

    assert_receive {:told, {:caret, :caret, %{caret: %CaretGeometry{line: 0, utf16_offset: 7}}}},
                   30_000

    keys(live, ["a", "b"])
    assert_receive {:told, {:transaction, {:edit, 1}, %{transaction: first, revision: _}}}, 30_000

    assert_receive {:told, {:transaction, {:edit, 1}, %{transaction: second, revision: last}}},
                   30_000

    assert [%Edit{text: "a", range: %TextRange{start: %Position{line: 0, utf16_offset: 7}}}] =
             first.edits

    assert_receive {:told,
                    {:selection, :selection,
                     %{selections: [%Selection{head: %Position{line: 0, utf16_offset: 9}}]}}},
                   30_000

    {:ok, snapshot} = Buffer.snapshot(buffer)
    assert snapshot.text == "one twoab\nthree\n"
    assert snapshot.revision >= last

    # What is told is enough to keep another copy of the text.
    for %Transaction{} = transaction <- [first, second] do
      {:ok, now} = Buffer.snapshot(copy)
      {:ok, _result} = Buffer.transact(copy, %{transaction | base_revision: now.revision})
    end

    assert {:ok, %{text: "one twoab\nthree\n"}} = Buffer.snapshot(copy)

    click(live, "other")
    assert_receive {:told, {:blur, :out, %{}}}, 30_000
  end

  @tag x11()
  test "Enter sends the text of one that submits", %{windows: windows} do
    {:ok, buffer} = Buffer.new("")

    view = fn assigns ->
      ~HOB"""
      <div id="page" class="w-full h-full bg-white text-black">
        <text_surface
          id="draft"
          class="w-full h-[100px]"
          buffer={assigns.buffer}
          submit_policy="submit"
          on_submit={{:send, :draft}}
        />
      </div>
      """
    end

    live = live(windows, %{buffer: buffer}, view)
    click(live, "page", {30, 12})
    keys(live, ["h", "i", "Return"])
    assert_receive {:told, {:submit, {:send, :draft}, "hi"}}, 30_000
  end
end

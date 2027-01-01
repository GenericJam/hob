defmodule Hob.Test.Native.AnotherBufferTest do
  # Another `Hob.Text.Buffer` under the same id is another document, as when an editor opens
  # another file. Whatever it takes over from the last one lands in the wrong file.
  use Hob.Test, native: [size: {400, 300}]

  alias Hob.Text.{Buffer, Edit, Position, Selection, Transaction}

  # Cmd+End does nothing on a Mac.
  @to_the_end if match?({:unix, :darwin}, :os.type()), do: "cmd-down", else: "ctrl-end"

  defmodule EditorView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div id="around" class="w-full h-[100px]">
        <text_surface
          id="document"
          class="w-full h-full"
          buffer={@buffer}
          soft_wrap={assigns[:wrap] == true}
          focus_request={1}
          phx-transaction="edited"
          phx-selection-change="selected"
          phx-viewport-change="scrolled"
        />
      </div>
      """
    end
  end

  defmodule TwoView do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <text_surface id="one" class="w-full h-[60px]" buffer={@buffer} focus_request={1} />
        <text_surface id="two" class="w-full h-[60px]" buffer={@buffer} />
      </div>
      """
    end
  end

  for {name, revision} <- [lower: 3, equal: 5, higher: 9] do
    test "one with a #{name} revision is shown, and typed into", %{ui: ui} do
      first = buffer("first", revision: 5)
      second = buffer("second", revision: unquote(revision))
      open(ui, first)
      open(ui, second)
      assert shown(ui) == "second"

      type(ui, "a")
      settle(ui)
      assert kept(second) == "asecond"
      assert kept(first) == "first"
      assert shown(ui) == "asecond"
    end
  end

  test "what was typed before stays in the first one, and can't be undone into the second",
       %{ui: ui} do
    first = buffer("first")
    second = buffer("second")
    open(ui, first)
    type(ui, "a")
    press(ui, "secondary-a")
    settle(ui)

    open(ui, second)
    assert shown(ui) == "second"
    press(ui, "secondary-z")
    settle(ui)
    assert shown(ui) == "second"

    # With the selection of the first one this would have replaced it all.
    type(ui, "b")
    settle(ui)
    assert kept(second) == "bsecond"
    press(ui, "secondary-z")
    settle(ui)
    assert kept(second) == "second"
    assert kept(first) == "afirst"

    open(ui, first)
    assert shown(ui) == "afirst"
  end

  test "typed right before and right after it, each letter is in the buffer shown then",
       %{ui: ui} do
    first = buffer("")
    second = buffer("")
    open(ui, first)
    type(ui, "a")
    render(ui, EditorView, buffer: second)
    type(ui, "b")
    render(ui, EditorView, buffer: first)
    type(ui, "c")
    settle(ui)
    # A buffer keeps its own caret.
    assert {kept(first), kept(second)} == {"ac", "b"}
  end

  test "it begins at its own selection and is scrolled to it", %{ui: ui} do
    lines = Enum.map_join(1..100, "\n", &"line #{&1}")
    open(ui, buffer(lines))
    press(ui, @to_the_end)
    settle(ui)
    assert first_row() > 50

    open(ui, buffer(lines <> " more"))
    assert first_row() == 0

    at_the_end = [Selection.caret("primary", Position.new(99, 0), primary: true)]
    open(ui, buffer(lines <> "!", selections: at_the_end))
    assert first_row() > 50
  end

  test "one with the same text keeps the caret, the selection and the place", %{ui: ui} do
    lines = Enum.map_join(1..100, "\n", &"line #{&1}")
    open(ui, buffer(lines))
    press(ui, @to_the_end)
    settle(ui)
    row = first_row()

    second = buffer(lines)
    open(ui, second)
    refute first_row() == 0
    assert row > 50

    type(ui, "!")
    settle(ui)
    assert kept(second) == lines <> "!"
    assert first_row() > 50
  end

  test "one with the same text stays where it was scrolled to, away from the caret", %{ui: ui} do
    lines = Enum.map_join(1..100, "\n", &"line #{&1}")
    open(ui, buffer(lines))
    scroll(ui, "around", delta: {0, -600})
    settle(ui)
    row = first_row()
    assert row > 10

    second = buffer(lines)
    open(ui, second)
    assert first_row() == row
    type(ui, "a")
    settle(ui)
    assert kept(second) == "a" <> lines
  end

  test "what was typed can't be undone into one with the same text", %{ui: ui} do
    open(ui, buffer(""))
    type(ui, "a")
    press(ui, "backspace")
    settle(ui)

    second = buffer("")
    open(ui, second)
    press(ui, "secondary-z")
    settle(ui)
    assert kept(second) == ""
  end

  test "the transaction and the selection that are told are of the new one", %{ui: ui} do
    open(ui, buffer("first"))
    open(ui, buffer("second", revision: 7))
    forget_events()
    type(ui, "a")
    settle(ui)

    assert_receive {:hob, _ui,
                    {:event, %{event: "edited", revision: 8, value: %{base_revision: 7}}}}

    refute_received {:hob, _ui, {:event, %{event: "edited"}}}
  end

  test "two surfaces with one buffer show the same", %{ui: ui} do
    buffer = buffer("one")
    render(ui, TwoView, buffer: buffer)
    settle(ui)
    type(ui, "x")

    for _frame <- 1..3 do
      render(ui, TwoView, buffer: buffer)
      settle(ui)
    end

    assert [_first, _second] = Regex.scan(~r/- textbox[^:]*: xone/, aria_snapshot(ui))

    # A caret that moves in one isn't pushed back by the other.
    press(ui, "end")
    settle(ui)
    {:ok, %{revision: revision, selections: selections}} = Buffer.snapshot(buffer)
    assert [%{head: %Position{line: 0, utf16_offset: 4}}] = selections

    for _frame <- 1..3 do
      render(ui, TwoView, buffer: buffer)
      settle(ui)
    end

    assert {:ok, %{revision: ^revision, selections: ^selections}} = Buffer.snapshot(buffer)
  end

  test "an edit, an undo and a redo of the app's own are shown", %{ui: ui} do
    buffer = buffer("one")
    open(ui, buffer)

    {:ok, snapshot} = Buffer.snapshot(buffer)
    caret = [Selection.caret("primary", Position.new(0, 1), primary: true)]
    edit = Edit.insert(Position.new(0, 0), "x")
    change = Transaction.new(snapshot, id: "app", edits: [edit], selections: caret)
    {:ok, %{revision: revision}} = Buffer.transact(buffer, change)
    open(ui, buffer)
    assert shown(ui) == "xone"

    {:ok, %{revision: revision}} = Buffer.undo(buffer, revision)
    open(ui, buffer)
    assert shown(ui) == "one"

    {:ok, _snapshot} = Buffer.redo(buffer, revision)
    open(ui, buffer)
    assert shown(ui) == "xone"
    type(ui, "y")
    settle(ui)
    assert kept(buffer) == "xyone"
  end

  test "an edit of the app's own is drawn though the window has nothing new to show", %{ui: ui} do
    buffer = buffer("one")
    open(ui, buffer)
    insert(buffer, 0, "##")
    settle(ui)
    assert shown(ui) == "##one"
  end

  test "what somebody types while the app edits the same text is all there, and so is the app's",
       %{ui: ui} do
    buffer = buffer("one")
    open(ui, buffer)
    press(ui, "end")
    settle(ui)
    {:ok, copy} = Buffer.new("one")

    for letter <- ~w(a b c d e f g h) do
      insert(buffer, 0, "#")
      type(ui, letter)
    end

    settle(ui)
    assert kept(buffer) == "########oneabcdefgh"
    assert shown(ui) == "########oneabcdefgh"

    # What is told is enough to keep a copy, with the app's own edits in between.
    for _letter <- 1..8 do
      assert_received {:hob, _ui, {:event, %{event: "edited", value: %{edits: [edit]}}}}
      insert(copy, 0, "#")
      assert %{range: %{start: start}, text: text} = edit
      insert(copy, start.utf16_offset, text)
    end

    assert kept(copy) == kept(buffer)
  end

  test "an undo takes back the letter that was typed, and leaves the app's edit", %{ui: ui} do
    buffer = buffer("one")
    open(ui, buffer)
    insert(buffer, 0, "##")
    type(ui, "a")
    settle(ui)
    assert kept(buffer) == "##aone"
    press(ui, "secondary-z")
    settle(ui)
    assert {kept(buffer), shown(ui)} == {"##one", "##one"}
  end

  for {what, {from, to, text}, expected} <- [
        {"right at the caret", {3, 3, "#"}, "one#x two"},
        {"of the text around the caret", {1, 5, ""}, "oxwo"},
        {"of the line that is typed in", {0, 7, "ONE!"}, "ONE!x"}
      ] do
    test "a letter stays beside an edit #{what}", %{ui: ui} do
      buffer = buffer("one two")
      open(ui, buffer)
      for _step <- 1..3, do: press(ui, "right")
      settle(ui)
      {:ok, snapshot} = Buffer.snapshot(buffer)
      assert [%{head: %{utf16_offset: 3}}] = snapshot.selections
      range = Hob.Text.Range.new(Position.new(0, unquote(from)), Position.new(0, unquote(to)))
      start = [Selection.caret("primary", Position.new(0, 0), primary: true)]
      edits = [Edit.new(range, unquote(text))]
      change = Transaction.new(snapshot, id: "app", edits: edits, selections: start)
      {:ok, _result} = Buffer.transact(buffer, change)
      type(ui, "x")
      settle(ui)
      assert {kept(buffer), shown(ui)} == {unquote(expected), unquote(expected)}
    end
  end

  test "of what was selected only that is replaced which the app has left alone", %{ui: ui} do
    buffer = buffer("one two three")
    open(ui, buffer)
    press(ui, "secondary-a")
    settle(ui)
    {:ok, snapshot} = Buffer.snapshot(buffer)
    two = Hob.Text.Range.new(Position.new(0, 4), Position.new(0, 7))
    edits = [Edit.new(two, "TWO")]
    change = Transaction.new(snapshot, id: "app", edits: edits, selections: snapshot.selections)
    {:ok, _result} = Buffer.transact(buffer, change)
    type(ui, "x")
    settle(ui)
    assert kept(buffer) in ["xTWO", "x"]
    assert shown(ui) == kept(buffer)
  end

  test "the app still puts the caret where it wants after its own edit", %{ui: ui} do
    buffer = buffer("one two")
    open(ui, buffer)
    press(ui, "right")
    settle(ui)
    {:ok, snapshot} = Buffer.snapshot(buffer)
    change(buffer, snapshot, 0, "##", 9)
    settle(ui)
    type(ui, "x")
    settle(ui)
    assert kept(buffer) == "##one twox"
  end

  @lines Enum.map_join(1..100, "\n", &"line #{&1}")

  for {name, row, text, lines} <- [
        {"below", 99, "more ", 0},
        {"above", 1, "more\nand more\n", 2},
        # It takes more than one row in a field of this width.
        {"above that wraps", 1, String.duplicate("many words ", 30) <> "\n", 1}
      ] do
    test "an edit #{name} leaves a reader where they are", %{ui: ui} do
      buffer = buffer(@lines)
      render(ui, EditorView, buffer: buffer, wrap: unquote(name =~ "wraps"))
      settle(ui)
      scroll(ui, "around", delta: {0, -605})
      settle(ui)
      before = last_place()
      assert before.first_visible_row > 10

      {:ok, snapshot} = Buffer.snapshot(buffer)
      change(buffer, snapshot, {unquote(row), 0}, unquote(text), 0)
      settle(ui)
      settle(ui)
      # Told only if it is another.
      place = last_place() || before
      assert place.first_visible_row == before.first_visible_row + unquote(lines)
      # Whole rows further, so each line is where it was.
      rows = (before.scroll_y - place.scroll_y) / before.line_height
      assert_in_delta rows, round(rows), 0.05
      assert if(unquote(name =~ "wraps"), do: rows > 1.5, else: round(rows) == unquote(lines))
    end
  end

  test "a caret that was in view still is after an edit above it", %{ui: ui} do
    buffer = buffer(@lines)
    open(ui, buffer)
    press(ui, @to_the_end)
    settle(ui)
    assert first_row() > 50
    {:ok, %{selections: [%{head: head}]} = snapshot} = Buffer.snapshot(buffer)
    above = String.duplicate("more\n", 40)
    change(buffer, snapshot, {0, 0}, above, {head.line + 40, head.utf16_offset})
    settle(ui)
    settle(ui)
    assert first_row() > 90
  end

  test "what is typed in one surface is drawn in the other, whose caret stays", %{ui: ui} do
    buffer = buffer("one")
    render(ui, TwoView, buffer: buffer)
    settle(ui)
    focus(ui, "two")
    press(ui, "end")
    settle(ui)
    focus(ui, "one")
    type(ui, "x")
    settle(ui)
    assert [_first, _second] = Regex.scan(~r/- textbox[^:]*: xone/, aria_snapshot(ui))

    focus(ui, "two")
    type(ui, "y")
    settle(ui)
    assert kept(buffer) == "xoney"
    focus(ui, "one")
    type(ui, "z")
    settle(ui)
    assert kept(buffer) == "xzoney"
  end

  test "a selection made backwards by key goes on that way after an edit", %{ui: ui} do
    buffer = buffer("abcdefghij")
    open(ui, buffer)
    for _step <- 1..5, do: press(ui, "right")
    settle(ui)

    for start <- [4, 3, 2] do
      press(ui, "shift-left")
      settle(ui)
      assert selected(buffer) == {start, 5}
      add_at_end(buffer, "#")
      settle(ui)
    end

    type(ui, "X")
    settle(ui)
    assert kept(buffer) == "abXfghij###"
  end

  test "and so does one made by a drag to the left", %{ui: ui} do
    buffer = buffer("abcdefghij")
    open(ui, buffer)
    drag(ui, {60, 12}, {30, 12})
    settle(ui)
    {first, last} = selected(buffer)
    assert first > 0 and last > first
    add_at_end(buffer, "#")
    settle(ui)
    press(ui, "shift-left")
    settle(ui)
    assert selected(buffer) == {first - 1, last}
  end

  test "a selection that the app makes has the caret where the app says", %{ui: ui} do
    buffer = buffer("abcdefghij")
    open(ui, buffer)
    {:ok, snapshot} = Buffer.snapshot(buffer)
    backwards = Selection.new("primary", Position.new(0, 5), Position.new(0, 3), primary: true)
    edits = [Edit.insert(Position.new(0, 10), "#")]
    change = Transaction.new(snapshot, id: "app", edits: edits, selections: [backwards])
    {:ok, _result} = Buffer.transact(buffer, change)
    settle(ui)
    press(ui, "shift-left")
    settle(ui)
    assert selected(buffer) == {2, 5}
  end

  test "nor does the other's caret move when the app edits as well", %{ui: ui} do
    buffer = buffer("one")
    render(ui, TwoView, buffer: buffer)
    settle(ui)
    focus(ui, "two")
    press(ui, "end")
    settle(ui)
    focus(ui, "one")
    type(ui, "x")
    insert(buffer, 0, "##")
    settle(ui)
    focus(ui, "two")
    type(ui, "y")
    settle(ui)
    assert kept(buffer) == "##xoney"
  end

  defp selected(buffer) do
    {:ok, %{selections: [%{anchor: anchor, head: head}]}} = Buffer.snapshot(buffer)
    List.to_tuple(Enum.sort([anchor.utf16_offset, head.utf16_offset]))
  end

  # With the selection as the buffer has it, which is what an app can know.
  defp add_at_end(buffer, text) do
    {:ok, snapshot} = Buffer.snapshot(buffer)
    edits = [Edit.insert(Position.new(0, String.length(snapshot.text)), text)]
    id = "app-#{System.unique_integer()}"
    change = Transaction.new(snapshot, id: id, edits: edits, selections: snapshot.selections)
    {:ok, _result} = Buffer.transact(buffer, change)
  end

  defp change(buffer, snapshot, at, text, caret) do
    edits = [Edit.insert(position(at), text)]
    caret = [Selection.caret("primary", position(caret), primary: true)]
    id = "app-#{System.unique_integer()}"
    change = Transaction.new(snapshot, id: id, edits: edits, selections: caret)
    {:ok, _result} = Buffer.transact(buffer, change)
  end

  defp position({line, offset}), do: Position.new(line, offset)
  defp position(offset), do: Position.new(0, offset)

  # The caret goes along, as the app has to say where it is afterwards.
  defp insert(buffer, offset, text) do
    {:ok, %{selections: [%{head: %{utf16_offset: caret}}]} = snapshot} = Buffer.snapshot(buffer)
    caret = if caret >= offset, do: caret + String.length(text), else: caret
    edits = [Edit.insert(Position.new(0, offset), text)]
    id = "app-#{System.unique_integer()}"
    caret = [Selection.caret("primary", Position.new(0, caret), primary: true)]
    change = Transaction.new(snapshot, id: id, edits: edits, selections: caret)
    {:ok, _result} = Buffer.transact(buffer, change)
  end

  defp open(ui, buffer) do
    render(ui, EditorView, buffer: buffer)
    settle(ui)
  end

  defp buffer(text, opts \\ []) do
    {:ok, buffer} = Buffer.new(text, opts)
    buffer
  end

  defp kept(buffer) do
    {:ok, %{text: text}} = Buffer.snapshot(buffer)
    text
  end

  defp shown(ui) do
    [_all, text] = Regex.run(~r/- textbox[^:]*: (.*)/, aria_snapshot(ui))
    text
  end

  defp forget_events do
    receive do
      {:hob, _ui, {:event, _event}} -> forget_events()
    after
      0 -> :ok
    end
  end

  # The last that was told, `nil` if none was since.
  defp last_place(place \\ nil) do
    receive do
      {:hob, _ui, {:event, %{event: "scrolled", value: place}}} -> last_place(place)
    after
      0 -> place
    end
  end

  defp first_row, do: with(%{first_visible_row: row} <- last_place(), do: row)
end

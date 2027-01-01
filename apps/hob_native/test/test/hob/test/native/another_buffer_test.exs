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

  # Of the last place that was told.
  defp first_row(row \\ nil) do
    receive do
      {:hob, _ui, {:event, %{event: "scrolled", value: %{first_visible_row: row}}}} ->
        first_row(row)
    after
      0 -> row
    end
  end
end

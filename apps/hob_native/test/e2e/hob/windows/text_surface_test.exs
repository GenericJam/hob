defmodule Hob.Windows.TextSurfaceE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Text.Buffer
  alias Hob.Text.CaretGeometry
  alias Hob.Text.Edit
  alias Hob.Text.Position
  alias Hob.Text.Range, as: TextRange
  alias Hob.Text.RangeGeometry
  alias Hob.Text.Selection
  alias Hob.Text.Transaction
  alias Hob.Text.Viewport
  alias Hob.Windows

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

  # Every editor meets this: the new process makes its buffer anew, under the same id.
  # Every test here clicks somewhere else: two clicks at one spot, soon after each other, select a word,
  # also in two windows.
  for {name, text, typed, x} <- [
        {"with what was saved, and the caret stays", "onea", "oneab", 250},
        {"with something else", "other", "bother", 200}
      ] do
    @tag x11()
    test "after a crash the new process's buffer is shown and typed into, #{name}", %{
      windows: windows
    } do
      test = self()
      {:ok, saved} = Agent.start_link(fn -> "one" end)

      view = fn assigns ->
        # The buffer is the process's own.
        buffer =
          Process.get(:buffer) ||
            (
              {:ok, buffer} = Buffer.new(Agent.get(saved, & &1))
              send(test, {:made, buffer})
              Process.put(:buffer, buffer)
              buffer
            )

        assigns = Map.put(assigns, :buffer, buffer)

        ~HOB"""
        <div id="page" class="w-full h-full bg-white text-black">
          <text_surface id="note" class="w-full h-[100px]" buffer={@buffer} on_transaction={:edit} />
        </div>
        """
      end

      live = live(windows, %{}, view)
      assert_receive {:made, first}, 30_000
      click(live, "page", {unquote(x), 12})
      keys(live, "a")
      assert_receive {:told, {:transaction, :edit, %{transaction: _, revision: _}}}, 30_000
      assert {:ok, %{text: "onea"}} = Buffer.snapshot(first)
      Agent.update(saved, fn _text -> unquote(text) end)

      pid = Windows.whereis(windows, :live)
      monitor = Process.monitor(pid)
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}, 30_000
      assert_receive {:made, second}, 30_000
      assert eventually(fn -> assigns(windows, :live) != nil end)

      keys(live, "b")
      assert_receive {:told, {:transaction, :edit, %{transaction: _, revision: _}}}, 30_000
      assert {:ok, %{text: unquote(typed)}} = Buffer.snapshot(second)
      assert {:ok, %{text: "onea"}} = Buffer.snapshot(first)
    end
  end

  # A key can go up between an edit of the app's and its drawing. The caret of the text before was
  # taken for one in the new text then, and the next letters came in there.
  @tag x11()
  test "a key released over an edit of the app's leaves the caret where it is", %{
    windows: windows
  } do
    {:ok, buffer} = Buffer.new("one")

    live =
      live(windows, %{buffer: buffer, count: 0}, &note/1, fn event, assigns ->
        if event == :draw, do: %{count: assigns.count + 1}, else: %{}
      end)

    click(live, "page", {150, 12})
    drawn(windows, live.id)

    {_output, 0} = System.cmd("xdotool", ["keydown", "a"])
    assert_receive {:told, {:transaction, :edit, _typed}}, 30_000
    drawn(windows, live.id)
    put_at_start(buffer, "##")
    {_output, 0} = System.cmd("xdotool", ["keyup", "a"])

    send(Windows.whereis(windows, :live), :draw)
    assert_receive {:told, :draw}, 30_000
    keys(live, ["b", "c", "d"])
    for _letter <- 1..3, do: assert_receive({:told, {:transaction, :edit, _typed}}, 30_000)
    assert {:ok, %{text: "##oneabcd"}} = Buffer.snapshot(buffer)
  end

  # Between an edit of the app's and its drawing many a letter is typed.
  for {name, letters, pause, edits, every, x} <- [
        {"at an ordinary pace", 60, 60, 20, 200, 130},
        {"fast, with an edit every few milliseconds", 120, 10, 60, 15, 170}
      ] do
    @tag x11()
    test "every letter and every edit of the app's is there, #{name}", %{windows: windows} do
      {:ok, buffer} = Buffer.new("one")
      live = live(windows, %{buffer: buffer, count: 0}, &note/1)
      click(live, "page", {unquote(x), 12})
      drawn(windows, live.id)

      edits =
        Task.async(fn ->
          for n <- 1..unquote(edits),
              do: put_at_start(buffer, "#", n) && Process.sleep(unquote(every))
        end)

      letters = Enum.map(1..unquote(letters), &<<?a + rem(&1, 26)>>)
      Linux.press_fast!(letters, unquote(pause))
      Task.await(edits, 60_000)
      whole = String.duplicate("#", unquote(edits)) <> "one" <> Enum.join(letters)
      assert eventually(fn -> match?({:ok, %{text: ^whole}}, Buffer.snapshot(buffer)) end)
    end
  end

  # Of 240 keys each fourth is an arrow, left and right in turn, so the letters typed after a left one
  # go in before the last. Each edit says where the caret was that the buffer knew of.
  @tag x11()
  test "an arrow key counts, however many edits the app makes meanwhile", %{windows: windows} do
    {:ok, buffer} = Buffer.new("one")
    live = live(windows, %{buffer: buffer, count: 0}, &note/1)
    click(live, "page", {210, 12})
    drawn(windows, live.id)

    edits =
      Task.async(fn ->
        for n <- 1..90, do: put_at_start(buffer, "#", n) && Process.sleep(40)
      end)

    keys =
      for n <- 0..239 do
        case rem(n, 8) do
          3 -> "Left"
          7 -> "Right"
          _letter -> <<?a + rem(n, 26)>>
        end
      end

    Linux.press_fast!(keys, 15)
    Task.await(edits, 60_000)
    whole = String.duplicate("#", 90) <> typed("one", keys)
    assert eventually(fn -> match?({:ok, %{text: ^whole}}, Buffer.snapshot(buffer)) end)
  end

  # The place of the caret is told when it is drawn somewhere else. The surface hasn't the focus: a
  # blinking caret would have the window drawn anyway.
  @tag x11()
  test "an edit of the app's own is drawn though no assign changed", %{windows: windows} do
    {:ok, buffer} = Buffer.new("one")

    view = fn assigns ->
      ~HOB"""
      <div id="page" class="w-full h-full bg-white text-black">
        <text_surface id="note" class="w-full h-[100px]" buffer={@buffer} on_caret={:caret} />
      </div>
      """
    end

    live = live(windows, %{buffer: buffer}, view)
    assert_receive {:told, {:caret, :caret, %{caret: %{utf16_offset: 0}}}}, 30_000
    drawn(windows, live.id)
    # The window draws itself a few times when it opens.
    Process.sleep(500)
    put_at_start(buffer, "##")
    assert_receive {:told, {:caret, :caret, %{caret: %{utf16_offset: 2}}}}, 5_000
  end

  @tag x11()
  test "an app that answers every letter with an edit loses none, and shows no more", %{
    windows: windows
  } do
    {:ok, buffer} = Buffer.new("one")

    answer = fn
      {:transaction, :edit, %{revision: n}}, _assigns -> put_at_start(buffer, "#", n) && %{}
      _other, _assigns -> %{}
    end

    live = live(windows, %{buffer: buffer, count: 0}, &note/1, answer)
    click(live, "page", {270, 12})
    drawn(windows, live.id)
    letters = Enum.map(1..90, &<<?a + rem(&1, 26)>>)
    Linux.press_fast!(letters, 20)
    whole = String.duplicate("#", 90) <> "one" <> Enum.join(letters)
    assert eventually(fn -> match?({:ok, %{text: ^whole}}, Buffer.snapshot(buffer)) end)
  end

  @tag x11()
  test "a selection that is being dragged ends with its document", %{windows: windows} do
    {:ok, first} = Buffer.new("one two three")
    {:ok, second} = Buffer.new("four five six")

    live =
      live(windows, %{buffer: first, count: 0}, &note/1, fn {:open, buffer}, _assigns ->
        %{buffer: buffer}
      end)

    press = &mouse(live, &1, &2)

    press.("down", 2.0)
    press.("move", 40.0)
    send(Windows.whereis(windows, :live), {:open, second})
    drawn(windows, live.id)
    press.("move", 90.0)
    press.("up", 90.0)
    drawn(windows, live.id)
    assert {:ok, %{selections: [%{anchor: place, head: place}]}} = Buffer.snapshot(second)
  end

  # What a field at the end of `text` has after `keys`.
  defp typed(text, keys) do
    {before, behind} =
      Enum.reduce(keys, {text, ""}, fn
        "Left", {before, behind} ->
          {rest, last} = String.split_at(before, -1)
          {rest, last <> behind}

        "Right", {before, behind} ->
          {next, rest} = String.split_at(behind, 1)
          {before <> next, rest}

        letter, {before, behind} ->
          {before <> letter, behind}
      end)

    before <> behind
  end

  defp note(assigns) do
    ~HOB"""
    <div id="page" class="w-full h-full bg-white text-black">
      <text_surface id="note" class="w-full h-[100px]" buffer={@buffer} on_transaction={:edit} />
      <text id="count">{@count}</text>
    </div>
    """
  end

  defp mouse(live, kind, x) do
    {:ok, runtime} = GPUI.runtime(live.id)
    button = [kind, "left", ""]
    {:ok, _ok} = Backend.inject_input(runtime, live.id, button, [x, 12.0, 0.0, 0.0, 1.0], [])
    :ok
  end

  # The app says where the caret is afterwards, so it goes along.
  # Again if a letter came in between.
  defp put_at_start(buffer, text, id \\ 0) do
    {:ok, %{selections: [%{head: %{utf16_offset: offset}}]} = snapshot} = Buffer.snapshot(buffer)
    edits = [Edit.insert(Position.new(0, 0), text)]

    caret = [
      Selection.caret("primary", Position.new(0, offset + String.length(text)), primary: true)
    ]

    change = Transaction.new(snapshot, id: "app-#{id}", edits: edits, selections: caret)

    with {:error, {:stale_revision, _now}} <- Buffer.transact(buffer, change),
         do: put_at_start(buffer, text, id)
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

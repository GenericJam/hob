defmodule Hob.Windows.TransfersE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.UI

  @tag x11()
  test "a row is dragged onto another", %{windows: windows} do
    view = fn _assigns ->
      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white">
        <div
          :for={id <- ["a", "b"]}
          id={"row-" <> id}
          class="w-full h-[60px]"
          drag_id={id}
          drop_axis="vertical"
          on_drag_start={{:start, id}}
          on_drag_end={{:end, id}}
          on_drag_over={{:over, id}}
          on_drop={{:onto, id}}
        >
          <text>{id}</text>
        </div>
      </div>
      """
    end

    live = live(windows, %{}, view)
    {x, y} = point(live, "row-a", :middle)
    Linux.drag!(live.window, x, y, x + 10, y + 80)

    assert_receive {:told, {:drag_start, {:start, "a"}, %{drag_id: "a"}}}, 30_000
    assert_receive {:told, {:drag_over, {:over, "b"}, %{drag_id: "a", side: :before}}}, 30_000
    assert_receive {:told, {:drag_over, {:over, "b"}, %{drag_id: "a", side: :after}}}, 30_000
    assert_receive {:told, {:drop, {:onto, "b"}, info}}, 30_000
    assert info == %{drag_id: "a", side: :after}
    assert_receive {:told, {:drag_end, {:end, "a"}, %{drag_id: "a"}}}, 30_000
  end

  # The window gets what the system sends for a file manager's drag. No other program is there to
  # drag from.
  test "files are dragged over a drop target, away, and dropped on it", %{windows: windows} do
    view = fn _assigns ->
      ~HOB"""
      <div class="w-full h-full bg-white">
        <UI.drop_target
          id="zone"
          class="w-[200px] h-[100px]"
          on_drag_enter={:enter}
          on_drag_over={:over}
          on_drag_leave={:leave}
          on_drop={{:add, 1}}
        >
          <text>Drop here</text>
        </UI.drop_target>
      </div>
      """
    end

    live = live(windows, %{}, view)
    paths = ["/tmp/a b.pdf", "/tmp/café.png"]

    drag = fn kind, x, y ->
      drag_files(live, kind, x, y, if(kind == "file_enter", do: paths, else: []))
    end

    drag.("file_enter", 20.0, 20.0)
    drag.("file_move", 40.0, 50.0)
    assert_receive {:told, {:drag_enter, :enter, %{paths: ^paths, x: _, y: _}}}, 30_000
    assert_receive {:told, {:drag_over, :over, over}}, 30_000
    assert over == %{x: 40.0, y: 50.0}
    drag.("file_move", 300.0, 200.0)
    assert_receive {:told, {:drag_leave, :leave, %{x: 300.0, y: 200.0} = left}}, 30_000
    refute Map.has_key?(left, :paths)

    drag.("file_move", 60.0, 70.0)
    assert_receive {:told, {:drag_enter, :enter, %{paths: ^paths}}}, 30_000
    drag.("file_drop", 60.0, 70.0)
    assert_receive {:told, {:drop, {:add, 1}, %{paths: ^paths, x: 60.0, y: 70.0}}}, 30_000
  end

  # From another program, through the X server. A long list comes in pieces.
  for {name, how} <- [
        {"at once", []},
        {"in pieces", ["in-pieces"]},
        {"dropped before the list is there", ["in-pieces", "drop-first"]}
      ] do
    @tag x11()
    test "5,000 files, one with a name that isn't UTF-8, #{name}", %{windows: windows} do
      view = fn _assigns ->
        ~HOB"""
        <div class="w-full h-full bg-white">
          <UI.drop_target id="zone" class="w-[200px] h-[100px]" on_drag_enter={:enter} on_drop={:add}>
            <text>Drop here</text>
          </UI.drop_target>
        </div>
        """
      end

      live = live(windows, %{}, view)

      paths = [
        <<"/photos/caf", 233, ".jpg">> | for(n <- 2..5_000, do: "/photos/2026/holiday #{n}.jpg")
      ]

      Linux.drag_files!(live.window, 60, 50, paths, unquote(how))

      assert_receive {:told, {:drag_enter, :enter, %{paths: ^paths}}}, 30_000
      assert_receive {:told, {:drop, :add, %{paths: ^paths, x: x, y: y}}}, 30_000
      assert {round(x), round(y)} == {60, 50}
    end
  end

  @tag x11()
  test "a button copies a text, and another reads it", %{windows: windows} do
    text = "café ✓ #{System.unique_integer([:positive])}"

    view = fn assigns ->
      ~HOB"""
      <div class="flex flex-col gap-4 p-4 w-full h-full bg-white">
        <UI.button id="copy" label="Copy" clipboard_text={assigns.text} on_copy={{:copied, 1}} />
        <UI.button id="paste" label="Paste" on_paste={{:pasted, 1}} />
      </div>
      """
    end

    live = live(windows, %{text: text}, view)
    click(live, "copy")
    assert_receive {:told, {:copy, {:copied, 1}, info}}, 30_000
    assert info == %{}
    click(live, "paste")
    assert_receive {:told, {:paste, {:pasted, 1}, %{text: ^text, paths: []}}}, 30_000
  end

  @tag x11()
  test "a line of code is copied with the keyboard", %{windows: windows} do
    view = fn assigns ->
      lines = [UI.code_line(%{id: "one", text: "IO.puts(1)"})]

      ~HOB"""
      <div id="page" class="flex flex-col w-full h-full bg-white">
        <UI.code_viewer
          id="code"
          label="Code"
          selected={assigns.line}
          on_change={:line}
          on_copy={{:copied, :line}}
          class="h-[100px]"
        >
          {lines}
        </UI.code_viewer>
        <UI.button id="paste" label="Paste" on_paste={:pasted} />
      </div>
      """
    end

    live =
      live(windows, %{line: nil}, view, fn
        {:change, :line, id}, _assigns -> %{line: id}
        _event, _assigns -> %{}
      end)

    click(live, "page", {100, 10})
    assert_receive {:told, {:change, :line, "one"}}, 30_000
    drawn(windows, live.id)
    Linux.key!(live.window, "ctrl+c")
    assert_receive {:told, {:copy, {:copied, :line}, %{}}}, 30_000
    click(live, "paste")
    assert_receive {:told, {:paste, :pasted, %{text: "IO.puts(1)"}}}, 30_000
  end

  defp drag_files(live, kind, x, y, paths) do
    {:ok, runtime} = GPUI.runtime(live.id)
    numbers = [x, y, 0.0, 0.0, 0.0]
    {:ok, _ok} = Backend.inject_input(runtime, live.id, [kind, "", "" | paths], numbers, [])
    drawn(live.windows, live.id)
  end
end

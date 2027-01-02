defmodule Hob.Windows.TransfersE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.TestSupport.Desktop.Linux
  alias Hob.UI
  alias Hob.Windows

  for {list, row} <- [div: :div, list: :item] do
    @tag x11()
    test "a row is dragged onto another: #{row} in a #{list}", %{windows: windows} do
      view = fn _assigns -> rows(unquote(list), unquote(row)) end
      live = live(windows, %{}, view)
      {x, y} = point(live, "row-a", :middle)
      Linux.drag!(live.window, x, y, x + 10, y + 80)

      assert_receive {:told, {:drag_start, {:start, "a"}, %{drag_id: "a"}}}, 30_000
      assert_receive {:told, {:drag_over, {:over, "b"}, %{drag_id: "a", side: :before}}}, 30_000
      assert_receive {:told, {:drag_over, {:over, "b"}, %{drag_id: "a", side: :after}}}, 30_000
      assert_receive {:told, {:drop, {:onto, "b"}, info}}, 30_000
      assert info == %{drag_id: "a", side: :after}
      assert_receive {:told, {:drag_end, {:end, "a"}, %{drag_id: "a"}}}, 30_000

      # Below the rows, on the list itself.
      {x, y} = point(live, "row-b", :middle)
      Linux.drag!(live.window, x, y, x + 10, y + 80)
      assert_receive {:told, {:drop, :last, %{drag_id: "b"}}}, 30_000
    end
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
  for how <- ["at-once", "text-first", "in-pieces", "drop-first", "late-answer"] do
    @tag x11()
    test "5,000 files, one with a name that isn't UTF-8: #{how}", %{windows: windows} do
      live = live(windows, %{}, &zone/1)

      paths = [
        <<"/photos/caf", 233, ".jpg">> | for(n <- 2..5_000, do: "/photos/2026/no #{n}.jpg")
      ]

      assert Linux.drag_files!(live.window, 60, 50, paths, unquote(how)) == "taken"

      assert_receive {:told, {:drag_enter, :enter, %{paths: ^paths}}}, 30_000
      assert_receive {:told, {:drop, :add, %{paths: ^paths, x: x, y: y}}}, 30_000
      assert {round(x), round(y)} == {60, 50}
      refute_received {:told, _more}
    end
  end

  # A program that sends too much, or never comes to an end, costs no memory and no drag after it.
  for {how, refused?} <- [
        {"announces-1gb", true},
        {"endless", true},
        {"trickles", false},
        {"silent", false},
        {"wrong-type", false},
        {"only-text", false},
        {"dies", false}
      ] do
    @tag x11()
    test "a source that means harm, and the next drag: #{how}", %{windows: windows} do
      live = live(windows, %{}, &zone/1)
      before = resident_mb()
      told = Linux.drag_files!(live.window, 60, 50, ["/a/file", "/b/file"], unquote(how))
      assert told == if(unquote(how) == "dies", do: "died", else: "refused")
      assert resident_mb() - before < 200

      if unquote(refused?),
        do: assert_receive({:told, {:drop, :add, %{refused: :too_large}}}, 30_000)

      assert Linux.drag_files!(live.window, 60, 50, ["/next"]) == "taken"
      assert_receive {:told, {:drag_enter, :enter, %{paths: ["/next"]}}}, 30_000
      assert_receive {:told, {:drop, :add, %{paths: ["/next"]}}}, 30_000
      refute_received {:told, _more}
    end
  end

  @tag x11()
  test "more than 100,000 files are refused", %{windows: windows} do
    live = live(windows, %{}, &zone/1)
    paths = for n <- 0..100_000, do: "/#{n}"
    assert Linux.drag_files!(live.window, 60, 50, paths) == "refused"
    assert_receive {:told, {:drop, :add, %{refused: :too_large}}}, 30_000
    refute_received {:told, _more}
  end

  # The window closes between the drop and the list. Nobody got the files.
  @tag x11()
  test "a window that closes in the middle of a drag takes nothing", %{windows: windows} do
    live = live(windows, %{}, &zone/1)
    assert Linux.drag_files!(live.window, 60, 50, ["/a"], "window-closes") == "refused"
    assert eventually(fn -> Windows.whereis(windows, :live) == nil end)
  end

  @tag x11()
  test "a source that dies over the window has left it", %{windows: windows} do
    live = live(windows, %{}, &zone/1)
    assert Linux.drag_files!(live.window, 60, 50, ["/a"], "dies-over-it") == "died"
    assert_receive {:told, {:drag_enter, :enter, %{paths: ["/a"]}}}, 30_000
    assert_receive {:told, {:drag_leave, :leave, _info}}, 30_000

    assert Linux.drag_files!(live.window, 60, 50, ["/next"]) == "taken"
    assert_receive {:told, {:drop, :add, %{paths: ["/next"]}}}, 30_000
  end

  defp rows(list, row) do
    rows =
      for id <- ["a", "b"] do
        %Hob.Element{
          type: row,
          attrs: [
            id: "row-" <> id,
            class: "w-full h-[60px]",
            drag_id: id,
            drop_axis: "vertical",
            on_drag_start: {:start, id},
            on_drag_end: {:end, id},
            on_drag_over: {:over, id},
            on_drop: {:onto, id}
          ],
          children: [~HOB"<text>{id}</text>"]
        }
      end

    attrs = [id: "rows", class: "flex flex-col w-full h-full bg-white", on_drop: :last]
    %Hob.Element{type: list, attrs: attrs, children: rows}
  end

  defp zone(_assigns) do
    ~HOB"""
    <div class="w-full h-full bg-white">
      <UI.drop_target
        id="zone"
        class="w-[200px] h-[100px]"
        on_drag_enter={:enter}
        on_drag_leave={:leave}
        on_drop={:add}
      >
        <text>Drop here</text>
      </UI.drop_target>
    </div>
    """
  end

  # As an app shows it: raw, in a text and in a field.
  @tag x11()
  test "a name that isn't UTF-8 is shown, and the field with it isn't edited", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white">
        <UI.drop_target id="zone" class="w-[200px] h-[100px]" on_drop={:add}>
          <text id="name">{@name}</text>
        </UI.drop_target>
        <UI.input id="field" label={@name} value={@name} on_change={:name} />
      </div>
      """
    end

    handle = fn
      {:drop, :add, %{paths: [path]}}, _assigns -> %{name: Path.basename(path)}
      {:change, :name, name}, _assigns -> %{name: name}
    end

    live = live(windows, %{name: "none"}, view, handle)
    name = <<"caf", 233, ".jpg">>
    assert Linux.drag_files!(live.window, 60, 50, ["/photos/" <> name]) == "taken"
    assert_receive {:told, {:drop, :add, _info}}, 30_000
    drawn(windows, live.id)
    assert assigns(windows, :live).name == name
    assert element(live.id, "field").value == "caf\uFFFD.jpg"

    # Behind the text.
    field = element(live.id, "field")
    click(live, "field", {field.width - 10, field.height / 2})
    keys(live, "x")
    assert_receive {:told, {:change, :name, "caf\uFFFD.jpgx"}}, 30_000
    drawn(windows, live.id)
    refute_received {:told, _more}
    assert element(live.id, "field").value == "caf\uFFFD.jpgx"
  end

  # What this program, GPUI in it, has in memory.
  defp resident_mb do
    [_all, kilobytes] = Regex.run(~r/VmRSS:\s+(\d+) kB/, File.read!("/proc/self/status"))
    div(String.to_integer(kilobytes), 1_024)
  end

  @tag x11()
  test "a button copies a text, and another reads it", %{windows: windows} do
    text = "café ✓ #{System.unique_integer([:positive])}"

    view = fn assigns ->
      ~HOB"""
      <div class="flex flex-col gap-4 p-4 w-full h-full bg-white">
        <UI.button id="copy" label="Copy" clipboard_text={@text} on_copy={{:copied, 1}} />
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

  for {how, text} <- [
        {"at-once", "beside them"},
        {"in-pieces", "beside them"},
        {"slowly", "beside them"},
        {"picture", "beside them"},
        {"no-text", nil}
      ] do
    @tag x11()
    test "files copied in another program are pasted: #{how}", %{windows: windows} do
      live = live(windows, %{}, &paste/1)
      paths = [<<"/photos/caf", 233, ".jpg">> | for(n <- 2..5_000, do: "/photos/no #{n}.jpg")]
      Linux.copy_files!(Enum.map(paths, &Linux.file_uri/1), unquote(how))
      click(live, "paste")
      assert_receive {:told, {:paste, :pasted, info}}, 30_000
      assert info == %{text: unquote(text), paths: paths}
    end
  end

  # The address of a web page comes as such a list too.
  @tag x11()
  test "a list without a file of this computer is pasted as its text", %{windows: windows} do
    live = live(windows, %{}, &paste/1)
    Linux.copy_files!(["https://example.org/", "file://another-computer/a"], "at-once")
    click(live, "paste")
    assert_receive {:told, {:paste, :pasted, info}}, 30_000
    assert info == %{text: "beside them", paths: []}
  end

  @tag x11()
  test "a field takes the text beside copied files", %{windows: windows} do
    view = fn assigns ->
      ~HOB|<UI.input id="field" label="Field" value={@text} on_change={:text} />|
    end

    handle = fn {:change, :text, text}, _assigns -> %{text: text} end
    live = live(windows, %{text: ""}, view, handle)
    Linux.copy_files!(["file:///a"], "at-once")
    click(live, "field")
    Linux.key!(live.window, "ctrl+v")
    assert_receive {:told, {:change, :text, "beside them"}}, 30_000
  end

  @tag x11()
  test "without a text a field takes their names, each on a line", %{windows: windows} do
    view = fn assigns ->
      ~HOB|<UI.input id="field" label="Field" multiline={true} submit_policy="newline" value={@text} on_change={:text} />|
    end

    handle = fn {:change, :text, text}, _assigns -> %{text: text} end
    live = live(windows, %{text: ""}, view, handle)
    Linux.copy_files!(["file:///a%20b", "file:///c"], "no-text")
    click(live, "field")
    Linux.key!(live.window, "ctrl+v")
    assert_receive {:told, {:change, :text, "/a b\n/c"}}, 30_000
  end

  for {how, expected} <- [
        {"announces-1gb", %{refused: :too_large}},
        {"endless", %{refused: :too_large}},
        {"trickles", %{text: "beside them", paths: []}},
        {"other-type", %{text: "beside them", paths: []}},
        {"silent", %{text: "beside them", paths: []}}
      ] do
    @tag x11()
    test "a clipboard that means harm, and the next copy: #{how}", %{windows: windows} do
      live = live(windows, %{}, &paste/1)
      before = resident_mb()
      Linux.copy_files!(["file:///a"], unquote(how))
      click(live, "paste")
      assert_receive {:told, {:paste, :pasted, info}}, 30_000
      assert info == unquote(Macro.escape(expected))
      assert resident_mb() - before < 200

      Linux.copy_files!(["file:///next"], "no-text")
      click(live, "paste")
      assert_receive {:told, {:paste, :pasted, info}}, 30_000
      assert info == %{text: nil, paths: ["/next"]}
    end
  end

  defp paste(_assigns) do
    ~HOB"""
    <div class="p-4 w-full h-full bg-white">
      <UI.button id="paste" label="Paste" on_paste={:pasted} />
    </div>
    """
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
          selected={@line}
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
end

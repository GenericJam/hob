defmodule Hob.Windows.AnyNameE2ETest do
  # A file's name as the ID of a row, of what is dragged and of a choice. On Linux it may be any bytes.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Inspector
  alias Hob.TestSupport.Desktop.Linux

  @cafe <<"caf", 233, ".jpg">>

  @tag x11()
  @tag :tmp_dir
  test "a file in any encoding is dragged, chosen and found", %{windows: windows, tmp_dir: folder} do
    for file <- ["a.jpg", @cafe], do: File.write!(Path.join(folder, file), "")
    {:ok, files} = :file.list_dir_all(to_charlist(folder))
    files = files |> Enum.map(&if(is_binary(&1), do: &1, else: List.to_string(&1))) |> Enum.sort()
    assert files == ["a.jpg", @cafe]

    view = fn assigns ->
      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white text-black">
        <div
          :for={file <- @files}
          id={file}
          drag_id={file}
          drop_axis="vertical"
          class="w-full h-[40px]"
          on_drag_start={:start}
          on_drop={{:on, file}}
        >
          <text>{file}</text>
        </div>
        <Hob.UI.select id="one" label="File" value={@chosen} options={Enum.map(@files, &{&1, &1})} on_change={:chosen} />
        <Hob.UI.input id="name" label="Name" value={@name} on_change={:typed} />
      </div>
      """
    end

    live =
      live(windows, %{files: files, chosen: nil, name: ""}, view, fn
        {:change, :chosen, file}, _assigns -> %{chosen: file}
        {:change, :typed, name}, _assigns -> %{name: name}
        _other, _assigns -> %{}
      end)

    # As the inspector shows it, which takes the bytes as well.
    shown = "\\x:caf\\xE9.jpg"
    assert [%{id: ^shown}] = Inspector.find(windows, test_id: @cafe, tag: "div")

    assert [%{id: ^shown}] =
             Inspector.find(windows, test_id: shown, tag: "div")

    {x, y} = point(live, shown, {20, 20})
    Linux.drag!(live.window, x, y, x + 10, y - 30)
    assert_receive {:told, {:drag_start, :start, %{drag_id: @cafe}}}, 30_000
    assert_receive {:told, {:drop, {:on, "a.jpg"}, %{drag_id: @cafe}}}, 30_000

    Inspector.select_option(windows, "one", "caf\uFFFD.jpg")
    assert_receive {:told, {:change, :chosen, @cafe}}, 30_000
    assert File.exists?(Path.join(folder, assigns(windows, :live).chosen))

    Inspector.fill(windows, "name", shown)
    assert_receive {:told, {:change, :typed, ^shown}}, 30_000
  end
end

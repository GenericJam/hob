defmodule Hob.Windows.OpenE2ETest do
  # The windows of `open:` on the screen. `Hob.Windows.AppTest` has the rest, without one.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Native.GPUI
  alias Hob.Settings
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Shows
  alias Hob.Windows

  # The one of `WindowCase` has the screen.
  setup do: stop_supervised!(Windows)

  @tag x11()
  test "after a crash of Hob.Windows they are back where they were, and only once" do
    name = "e2e open #{System.unique_integer([:positive])}"
    on_exit(fn -> Settings.delete("hob.window_placement." <> name) end)

    options = [title: "first", size: {400, 300}, remember: name]
    first = {:first, Shows, %{test: self(), tree: ~HOB"<div></div>"}, options}
    start_supervised!({Windows, native: GPUI, name: __MODULE__, open: [first]})

    window = Linux.window_id!("first")
    Linux.move_window!(window, 210, 90)
    Linux.resize!(window, 450, 320)
    assert eventually(fn -> place() == {210, 90, 450, 320} end)
    pid = Windows.whereis(__MODULE__, :first)
    assert_receive {:told, ^pid, {:window, :place, %{x: 210.0, y: 90.0, width: 450.0}}}, 5_000

    windows = Process.whereis(__MODULE__)
    Process.exit(windows, :kill)
    assert eventually(fn -> Process.whereis(__MODULE__) not in [nil, windows] end)

    assert [%{name: :first}] = Windows.list(__MODULE__)
    assert eventually(fn -> match?([new] when new != window, on_screen()) end)
    assert place() == {210, 90, 450, 320}
  end

  defp on_screen do
    {output, _status} = System.cmd("xdotool", ["search", "--onlyvisible", "--name", "^first$"])
    String.split(output)
  end

  defp place do
    %{frame: frame} = Linux.window_info!(Linux.window_id!("first"))
    {frame.x, frame.y, frame.width, frame.height}
  end
end

defmodule Hob.Windows.OverflowE2ETest do
  # What doesn't fit in a window and can't be scrolled is lost. In development the log says so.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog
  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.TestSupport.Desktop.Shows

  # As one of the models wrote it that had read nothing of hob (`<div>` for its `<column>`): no
  # `h-full` on the outermost element.
  def written(assigns) do
    ~HOB"""
    <div class={["p-4 gap-3", @column && "flex flex-col"]}>
      <div id="head" class="h-[30px] shrink-0" />
      <div id="list" class={["gap-1 flex-1", @scrolls && "overflow-y-auto"]}>
        <div :for={n <- 1..50} id={"task-#{n}"} class="h-[30px]" />
      </div>
      <div id="foot" class="h-[30px] shrink-0" />
    </div>
    """
  end

  defp told(windows, tree) do
    capture_log(fn ->
      {:ok, id, _process} = open(windows, :large, Shows, %{tree: tree})
      _place = element(id, "foot")
      drawn(windows, id)
      Process.sleep(200)
      send(self(), {:foot, element(id, "foot")})
      :ok = Hob.Windows.close(windows, :large)
    end)
  end

  test "flex-1 and overflow-y-auto scroll in a root without a height", %{windows: windows} do
    refute told(windows, written(%{column: true, scrolls: true})) =~ "scrolls"
    assert_received {:foot, %{y: y, height: 30.0}}
    assert y in [254.0, 254]
  end

  test "a list that doesn't scroll is named, and by how much it is too high", %{windows: windows} do
    log = told(windows, written(%{column: true, scrolls: false}))
    assert log =~ ~r/its content is 1\d\d\d points higher than the window, and nothing scrolls/
    assert log =~ ~s(Give <div id="list"> class="overflow-y-auto")
    assert [_before, _after] = String.split(log, "nothing scrolls")
  end

  test "one that would scroll says what is missing around it", %{windows: windows} do
    log = told(windows, written(%{column: false, scrolls: true}))
    assert log =~ ~s(<div id="list"> would scroll, but nothing limits its size)
    assert log =~ ~s(class="flex flex-col min-h-0")
  end

  test "what scrolls, is cut off or stands by itself isn't told", %{windows: windows} do
    assigns = %{}

    for class <- ~w(overflow-y-auto overflow-hidden absolute) do
      tree = ~HOB"""
      <div class="relative flex flex-col">
        <div class={class}><div class="h-[2000px] w-[20px]" /></div>
        <div id="foot" />
      </div>
      """

      refute told(windows, tree) =~ "scrolls"
    end
  end
end

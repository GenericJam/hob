defmodule Hob.Windows.OverflowE2ETest do
  # What doesn't fit in a window and can't be scrolled is lost. In development the log says so.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog
  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Native.{Backend, GPUI}
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Shows
  alias Hob.UI.Overlay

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

  test "nor what stands by itself over the edge, of any kind", %{windows: windows} do
    assigns = %{}

    tree = ~HOB"""
    <div class="relative p-2">
      <div id="foot">Foot</div>
      <Hob.UI.button id="badge" label="A badge" class="absolute left-[380px] top-[290px]" on_click={:a} />
      <text class="absolute left-[390px] top-[290px]">A long text over the edge</text>
      <div class="absolute left-[390px] top-[290px] w-[90px] h-[90px]" />
      <Hob.UI.icon name="check" class="absolute left-[390px] top-[290px] size-16" />
    </div>
    """

    refute told(windows, tree) =~ "nothing scrolls"
  end

  test "what is cut off or scrolls one way is still told of the other", %{windows: windows} do
    for class <- ~w(overflow-x-hidden overflow-x-auto) do
      assigns = %{class: class}

      tree = ~HOB"""
      <div class="flex flex-col">
        <div id="foot" class={["shrink-0", @class]}><div class="w-[900px] h-[900px]" /></div>
      </div>
      """

      log = told(windows, tree)

      assert log =~
               ~s(600 points higher than the window, and nothing scrolls. Give <div id="foot">)

      refute log =~ "wider"
    end
  end

  def pushed(assigns) do
    ~HOB"""
    <div class="flex flex-col justify-center">
      <div :if={@scrolls} class="overflow-y-auto">{rows(assigns)}</div>
      <template :if={!@scrolls}>{rows(assigns)}</template>
    </div>
    """
  end

  defp rows(assigns), do: ~HOB(<div id="foot" class="h-[900px] shrink-0" />)

  test "what is pushed out at the top is told, and the advice brings all of it back", %{
    windows: windows
  } do
    log = told(windows, pushed(%{scrolls: false}))
    assert_received {:foot, %{y: -300.0}}

    assert log =~
             "600 points higher than the window, and nothing scrolls. 300 of them are above it"

    assert log =~ ~s(into a <div class="overflow-y-auto">, or leave out justify-center)

    refute told(windows, pushed(%{scrolls: true})) =~ "nothing scrolls"
    assert_received {:foot, %{y: +0.0}}
  end

  test "a window without a size is as large as ever, and not as what is in it", %{
    windows: windows
  } do
    assigns = %{}
    tree = ~HOB(<div id="all" class="p-4"><div class="w-[20px] h-[20px]" /></div>)

    {:ok, id, _process} = Hob.Windows.open(windows, :plain, Shows, %{tree: tree, test: self()})
    assert %{x: 0.0, y: 0.0, width: 800.0, height: 600.0} = element(id, "all")
  end

  @tag x11()
  test "it is told once, however often the window gets another size", %{windows: windows} do
    assigns = %{}

    tree = ~HOB"""
    <div class="flex flex-col">
      <div id="tall" class="h-[260px] shrink-0" />
    </div>
    """

    log =
      capture_log(fn ->
        {:ok, id, _process} = open(windows, :sized, Shows, %{tree: tree})
        window = Linux.window_id!("sized")
        for height <- [420, 270, 500], do: resized(window, id, height)
        send(self(), :fits)
      end)

    assert_received :fits
    refute log =~ "nothing scrolls"

    log =
      capture_log(fn ->
        {:ok, id, _process} = open(windows, :again, Shows, %{tree: tree})
        window = Linux.window_id!("again")
        for height <- [200, 420, 180, 300], do: resized(window, id, height)
      end)

    assert [_before, _after] = String.split(log, "60 points higher than the window")
    assert [_before, _after] = String.split(log, "nothing scrolls")
  end

  defp resized(window, id, height) do
    Linux.resize!(window, 400, height)
    {:ok, runtime} = GPUI.runtime(id)

    assert eventually(fn ->
             match?({:ok, %{height: at}} when at == height, Backend.inspect_layout(runtime, id))
           end)

    Process.sleep(100)
  end

  test "what is open over the window's edge isn't its content", %{windows: windows} do
    assigns = %{}

    content =
      ~HOB(<div id="foot" class="w-[700px] h-[900px] bg-red-500"><div class="h-[900px]" /></div>)

    assigns = Map.put(assigns, :content, content)

    for tree <- [
          ~HOB"""
          <div>
            <Overlay.popover id="it" label="More" open={true} on_change={:a}>
              <:trigger><text>More</text></:trigger>
              <:content>{@content}</:content>
            </Overlay.popover>
          </div>
          """,
          ~HOB"""
          <div>
            <Overlay.dialog id="it" title="Title" open={true} on_change={:a}>
              <:content>{@content}</:content>
            </Overlay.dialog>
          </div>
          """,
          ~HOB"""
          <div><layer id="layer" position_mode="window" position_x={300} position_y={200}>{@content}</layer></div>
          """
        ],
        do: refute(told(windows, tree) =~ "nothing scrolls")
  end

  defmodule WithMenus do
    @moduledoc false
    use Hob.Window

    import Hob.Menu

    @impl Hob.Window
    def menus(_assigns), do: [{"File", for(n <- 1..40, do: item("Item #{n}", n))}]

    @impl Hob.Window
    def render(assigns), do: ~HOB(<div id="foot" class="h-full"><div class="h-full" /></div>)
  end

  @tag x11()
  test "nor is a menu, and its bar leaves room for a page of full height", %{windows: windows} do
    log =
      capture_log(fn ->
        {:ok, id, _process} = open(windows, :menus, WithMenus, %{})
        assert %{y: bar, height: height} = element(id, "foot")
        assert bar > 10 and bar + height == 300
        Linux.click!(Linux.window_id!("menus"), 16, 12)
        Process.sleep(500)
      end)

    refute log =~ "nothing scrolls"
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

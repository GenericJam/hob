defmodule Hob.Test.Native.ClassesTest do
  # Where the classes of a template put things.
  use Hob.Test, native: [size: {400, 300}]

  import Hob.Template, only: [sigil_HOB: 2]

  defmodule Shown do
    @moduledoc false
    use Hob.View

    @impl Hob.View
    def render(assigns), do: assigns.tree
  end

  test "an auto margin takes what is left, and a negative one goes outside", %{ui: ui} do
    assigns = %{}

    show(ui, ~HOB"""
    <div class="w-full h-full">
      <div class="flex w-[200px]">
        <div id="left" class="w-[20px] h-[20px]" />
        <div id="pushed" class="w-[20px] h-[20px] ml-auto" />
      </div>
      <div class="w-[200px]"><div id="middle" class="w-[40px] h-[20px] mx-auto" /></div>
      <div class="flex flex-col h-[100px]">
        <div id="down" class="w-[20px] h-[20px] mt-auto" />
      </div>
      <div id="up" class="w-[20px] h-[20px] -mt-2 -ml-1" />
    </div>
    """)

    assert place(ui, "left") == {0, 0, 20, 20}
    assert place(ui, "pushed") == {180, 0, 20, 20}
    assert place(ui, "middle") == {80, 20, 40, 20}
    assert place(ui, "down") == {0, 120, 20, 20}
    assert place(ui, "up") == {-4, 132, 20, 20}
  end

  test "space-y and space-x put the same space between all, also where one is hidden", %{ui: ui} do
    assigns = %{}

    show(ui, ~HOB"""
    <div class="w-full h-full">
      <div class="space-y-2">
        <div id="a" class="h-[20px]" />
        <div class="hidden h-[20px]" />
        <div id="b" class="h-[20px]" />
      </div>
      <div class="space-x-4">
        <div id="c" class="w-[20px] h-[20px]" />
        <div id="d" class="w-[20px] h-[20px]" />
      </div>
    </div>
    """)

    assert place(ui, "a") == {0, 0, 400, 20}
    assert place(ui, "b") == {0, 28, 400, 20}
    assert {place(ui, "c"), place(ui, "d")} == {{0, 48, 20, 20}, {36, 48, 20, 20}}
  end

  test "a grid gives its columns the same width, and spans take several", %{ui: ui} do
    assigns = %{}

    show(ui, ~HOB"""
    <div class="w-full h-full">
      <div class="grid grid-cols-3 gap-[10px] w-[320px]">
        <div id="one" class="h-[20px]" />
        <div id="two" class="col-span-2 h-[20px]" />
        <div id="three" class="h-[20px]" />
        <div id="all" class="col-span-full h-[20px]" />
        <div id="tall" class="row-span-2" />
        <div id="beside" class="h-[20px]" />
        <div class="h-[20px]" />
        <div id="under" class="h-[20px]" />
      </div>
    </div>
    """)

    assert place(ui, "one") == {0, 0, 100, 20}
    assert place(ui, "two") == {110, 0, 210, 20}
    assert place(ui, "three") == {0, 30, 100, 20}
    assert place(ui, "all") == {0, 60, 320, 20}
    assert place(ui, "tall") == {0, 90, 100, 50}
    assert place(ui, "beside") == {110, 90, 100, 20}
    assert place(ui, "under") == {110, 120, 100, 20}
  end

  defp show(ui, tree) do
    render(ui, Shown, tree: tree)
    settle(ui)
  end

  defp place(ui, id) do
    %{x: x, y: y, width: width, height: height} = bounds(ui, id)
    {round(x), round(y), round(width), round(height)}
  end
end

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

  test "one child can stand elsewhere, and have a shape", %{ui: ui} do
    assigns = %{words: String.duplicate("word ", 30)}

    show(ui, ~HOB"""
    <div class="w-full h-full">
      <div class="flex items-start h-[100px]">
        <div id="first" class="w-[20px] h-[20px]" />
        <div id="end" class="w-[20px] h-[20px] self-end" />
        <div id="center" class="w-[20px] h-[20px] self-center" />
        <div id="stretch" class="w-[20px] self-stretch" />
        <div id="square" class="w-[40px] aspect-square" />
        <div id="wide" class="w-[60px] aspect-3/2" />
      </div>
      <div class="w-[60px] leading-5"><text class="line-clamp-2">{@words}</text></div>
      <div id="after" class="h-[10px]" />
    </div>
    """)

    assert place(ui, "first") == {0, 0, 20, 20}
    assert place(ui, "end") == {20, 80, 20, 20}
    assert place(ui, "center") == {40, 40, 20, 20}
    assert place(ui, "stretch") == {60, 0, 20, 100}
    assert place(ui, "square") == {80, 0, 40, 40}
    assert place(ui, "wide") == {120, 0, 60, 40}
    assert place(ui, "after") == {0, 140, 400, 10}
  end

  test "auto and none take back what a class before them said", %{ui: ui} do
    show(ui, ~HOB"""
    <div class="flex flex-col items-start">
      <div id="auto" class="w-[90px] h-[90px] size-auto"><div class="w-[30px] h-[20px]" /></div>
      <div id="none" class="w-[60px] h-[10px] max-w-[20px] max-w-none" />
      <div id="both" class="flex flex-col w-auto"><div class="w-[50px] h-[10px]" /></div>
    </div>
    """)

    assert {0, 0, 30, 20} = place(ui, "auto")
    assert {0, 20, 60, 10} = place(ui, "none")
    assert {0, 30, 50, 10} = place(ui, "both")
  end

  # A style the native side doesn't know, or a value of it, refuses the whole tree.
  test "every class without a number, and every style of the schema, is taken and drawn", %{
    ui: ui
  } do
    valued = ~w(
      basis-1/2 inset-1 inset-x-1 inset-y-1 top-1 right-1 bottom-1 left-1 gap-1 gap-x-1 gap-y-1 p-1 px-1 py-1
      pt-1 pr-1 pb-1 pl-1 m-1 mx-1 my-1 -mt-1 mr-1/2 mb-1 ml-1 w-4 h-4 size-auto min-w-auto max-h-none min-w-1 max-w-md min-h-1 max-h-4
      bg-red-500 text-red-500 border-red-500 text-4xl leading-6 opacity-50 rounded-xl rounded-t-sm rounded-r-sm
      rounded-b-sm rounded-l-sm rounded-tl-sm rounded-tr-sm rounded-br-sm rounded-bl-full grid-cols-3
      grid-rows-2 col-span-2 row-span-2 line-clamp-2 aspect-3/2 hover:underline
    )

    classes = Hob.Tailwind.fixed() ++ valued

    styles =
      for class <- classes,
          {name, _value} <- Hob.Tailwind.normalize(class).style,
          uniq: true,
          do: name

    assert Hob.Schema.styles() -- styles == []

    for class <- classes do
      assigns = %{class: class}

      show(ui, ~HOB"""
      <div class="w-full h-full">
        <div id="with" class={@class}><text class={@class}>a</text></div>
        <div id="after" />
      </div>
      """)

      assert %{} = bounds(ui, "after"), class
    end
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

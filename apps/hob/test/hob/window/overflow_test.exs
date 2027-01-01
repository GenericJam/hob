defmodule Hob.Window.OverflowTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Window.Overflow
  alias Hob.Window.Tree

  defp down(tree, points, index),
    do: tree |> Tree.encode() |> Overflow.sentences(%{across: nil, down: {points, index}})

  test "it names the element to scroll, by its id or its place" do
    assigns = %{}

    tree = ~HOB"""
    <div class="flex flex-col">
      <div><text>Head {1}</text>lines</div>
      <div id="tasks"><div /></div>
      <div><div /><div><text>secret</text></div></div>
    </div>
    """

    assert down(tree, 1183.2, 4) == [
             "its content is 1184 points higher than the window, and nothing scrolls. " <>
               ~s(Give <div id="tasks"> class="overflow-y-auto")
           ]

    assert [sentence] = down(tree, 10.0, 8)

    assert sentence =~
             ~s(Give the 2nd <div> in the 3rd <div> in the outermost <div> class="overflow-y-auto", and ) <>
               ~s(the element around it class="flex flex-col min-h-0")

    refute sentence =~ "secret"
    assert [sentence] = down(tree, 10.0, 0)
    assert sentence =~ ~s(Give the <div> around everything class="overflow-y-auto")
  end

  test "one that would scroll but may be as high as it likes is told so" do
    assigns = %{}
    tree = ~HOB(<div><div>Head</div><div id="list" class="overflow-y-auto" /></div>)

    assert [sentence] = down(tree, 10.0, 0)

    assert sentence =~
             ~s(<div id="list"> would scroll, but nothing limits its size. Give the <div> around )

    assert sentence =~ ~s(everything class="flex flex-col min-h-0")
  end

  test "sideways, both ways, and of a tree that is another one by now" do
    assigns = %{}
    tree = Tree.encode(~HOB(<div><div id="strip" /></div>))

    assert [down, across] = Overflow.sentences(tree, %{across: {5.0, 1}, down: {3.0, 0}})
    assert down =~ "3 points higher"

    assert across =~
             ~s(5 points wider than the window, and nothing scrolls. Give <div id="strip"> class="overflow-x-auto")

    assert [lost] = Overflow.sentences(tree, %{across: nil, down: {3.0, 77}})
    assert lost =~ ~s(Give the element that is too large class="overflow-y-auto")
  end
end

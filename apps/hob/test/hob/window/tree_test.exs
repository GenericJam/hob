defmodule Hob.Window.TreeTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Event.Tag
  alias Hob.Window.Tree

  test "elements become plain maps, and anything else stays" do
    click = Tag.encode(:save)

    assert %{type: :div, children: [%{type: :button, attrs: %{"phx-click": ^click}}]} =
             Tree.encode(~HOB"<div><button on_click={:save}>Save</button></div>")

    assert Tree.encode({:editor, "text"}) == {:editor, "text"}
  end

  test "an event no window hears of is refused, however deep it is" do
    refused = [
      {~HOB|<div><div phx-scroll="moved"><text>a</text></div></div>|,
       ~r/phx-scroll on a div: .*only/},
      {~HOB"<div><button on_press={:a}>a</button></div>", ~r/on_press on a button: .*only/},
      {~HOB"<div><text on_click={:a}>a</text></div>", ~r/on_click on a text: .*never sends it/},
      {~HOB"<div on_change={:a}></div>", ~r/on_change on a div: .*never sends it/}
    ]

    for {element, message} <- refused,
        do: assert_raise(Tree.EventError, message, fn -> Tree.encode(element) end)

    assert %{type: :div} = Tree.encode(~HOB"<div phx-scroll={nil}></div>")
  end
end

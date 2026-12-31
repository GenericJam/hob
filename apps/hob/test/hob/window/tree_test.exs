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
    for element <- [
          ~HOB"""
          <div><div phx-scroll="moved"><text>a</text></div></div>
          """,
          ~HOB"<div><button on_press={:a}>a</button></div>"
        ] do
      assert_raise ArgumentError, ~r/hears of on_click and on_change only/, fn ->
        Tree.encode(element)
      end
    end

    assert %{type: :div} = Tree.encode(~HOB"<div phx-scroll={nil}></div>")
  end
end

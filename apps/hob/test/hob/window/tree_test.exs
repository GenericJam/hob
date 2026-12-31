defmodule Hob.Window.TreeTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.Element.RefusedError
  alias Hob.Event.Tag
  alias Hob.Window.Tree

  test "elements become plain maps, and anything else stays" do
    click = Tag.encode(:click, :save)

    assert %{type: :div, children: [%{type: :button, attrs: %{"phx-click": ^click}}]} =
             Tree.encode(~HOB"<div><button on_click={:save}>Save</button></div>")

    assert Tree.encode({:editor, "text"}) == {:editor, "text"}
  end

  test "an event no window hears of is refused, however deep it is" do
    refused = [
      {~HOB|<div><div phx-item-drop="moved"><text>a</text></div></div>|,
       ~r/phx-item-drop on a div: .*no event of that name yet/},
      {~HOB|<div><div phx-scroll="moved"><text>a</text></div></div>|,
       ~r/phx-scroll on a div: .*never sends it/},
      {~HOB"<div><div on_pointer={:a}></div></div>", ~r/on_pointer on a div without an id/},
      {~HOB"<scroll on_bounds={:a}></scroll>", ~r/on_bounds on a scroll without an id/},
      {~HOB"<div><button on_press={:a}>a</button></div>",
       ~r/on_press on a button: .*no event of that name yet/},
      {~HOB"<div><text on_click={:a}>a</text></div>", ~r/on_click on a text: .*never sends it/},
      {~HOB"<div on_change={:a}></div>", ~r/on_change on a div: .*never sends it/},
      {~HOB"<div on_submit={:a}></div>", ~r/on_submit on a div: .*never sends it/}
    ]

    for {element, message} <- refused,
        do: assert_raise(RefusedError, message, fn -> Tree.encode(element) end)

    assert %{type: :div} = Tree.encode(~HOB"<div phx-scroll={nil}></div>")
  end

  test "an image by reference is refused, and its ID isn't told" do
    image = %Element{type: :img, attrs: [raster: Hob.ResourceRef.new("secret", :raster)]}

    error =
      assert_raise RefusedError, fn -> Tree.encode(%Element{type: :div, children: [image]}) end

    assert error.message =~ "raster on a img"
    refute error.message =~ "secret"
  end

  test "something that could be dragged, but dropped nowhere, is refused" do
    assert_raise RefusedError, ~r/drag_id on a div: .*phx-item-drop/, fn ->
      Tree.encode(~HOB"""
      <div id="row" drag_id="row"></div>
      """)
    end
  end
end

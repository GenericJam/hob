defmodule Hob.Window.TreeTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element.RefusedError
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
        do: assert_raise(RefusedError, message, fn -> Tree.encode(element) end)

    assert %{type: :div} = Tree.encode(~HOB"<div phx-scroll={nil}></div>")
  end

  test "something that could be dragged, but dropped nowhere, is refused" do
    assert_raise RefusedError, ~r/drag_id on a div: .*phx-item-drop/, fn ->
      Tree.encode(~HOB"""
      <div id="row" drag_id="row"></div>
      """)
    end
  end

  test "a picture goes by its handle, and may be missing yet" do
    picture = %Hob.Picture{width: 2, height: 1, handle: make_ref()}
    assigns = %{page: picture}
    element = ~HOB|<div id="row" drag_image={assigns.page}><img raster={assigns.page} /></div>|

    assert %{attrs: %{drag_image: shown}, children: [%{attrs: %{raster: shown}}]} =
             Tree.encode(element)

    assert shown == %{__type__: :picture, handle: picture.handle, name: "#Hob.Picture<2x1>"}
    assert %{type: :img} = Tree.encode(~HOB"<img raster={nil} />")

    assert_raise ArgumentError, ~r/drag_image/, fn ->
      Tree.encode(~HOB|<div id="row" drag_image={7}></div>|)
    end
  end
end

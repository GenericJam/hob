defmodule Hob.Window.TreeTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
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
      {[type: :div, attrs: ["phx-scroll": "moved"]], ~r/phx-scroll on a div: .*only/},
      {[type: :button, attrs: [on_press: :a]], ~r/on_press on a button: .*only/},
      {[type: :text, attrs: [on_click: :a]], ~r/on_click on a text: .*never sends it/},
      {[type: :div, attrs: [on_change: :a]], ~r/on_change on a div: .*never sends it/}
    ]

    for {element, message} <- refused,
        do: assert_raise(RefusedError, message, fn -> Tree.encode(nested(element)) end)

    assert %{type: :div} = Tree.encode(nested(type: :div, attrs: ["phx-scroll": nil]))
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

  # Made by hand: a template with such an attribute doesn't compile.
  defp nested(fields), do: %Element{type: :div, children: [struct!(Element, fields)]}
end

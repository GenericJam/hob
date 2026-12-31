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
      {~HOB|<div><div phx-hit-test="moved"><text>a</text></div></div>|,
       ~r/phx-hit-test on a div: .*never sends it/},
      {~HOB|<div><div phx-hold="moved"><text>a</text></div></div>|,
       ~r/phx-hold on a div: .*no event of that name/},
      {~HOB|<div><div phx-scroll="moved"><text>a</text></div></div>|,
       ~r/phx-scroll on a div: .*never sends it/},
      {~HOB"<div><div on_pointer={:a}></div></div>", ~r/on_pointer on a div without an id/},
      {~HOB"<scroll on_bounds={:a}></scroll>", ~r/on_bounds on a scroll without an id/},
      {~HOB"<div><button on_press={:a}>a</button></div>",
       ~r/on_press on a button: .*no event of that name/},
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

  test "a drag that couldn't start, or a drop on nothing with a name, is refused" do
    assert_raise RefusedError, ~r/on a div without a drag_id/, fn ->
      Tree.encode(~HOB"""
      <div id="row" on_drag_start={:row}></div>
      """)
    end

    assert_raise RefusedError, ~r/on_drop on a div without an id/, fn ->
      Tree.encode(~HOB"<div on_drop={:row}></div>")
    end

    assert_raise RefusedError, ~r/on_drag_enter on a div: .*never sends it/, fn ->
      Tree.encode(~HOB|<div id="row" on_drag_enter={:row}></div>|)
    end
  end

  test "a row of a list can be dragged, and a list takes a drop" do
    assert %{children: [%{attrs: %{drag_id: "a"}}]} =
             Tree.encode(~HOB"""
             <list id="rows" on_drop={:last}>
               <item id="a" drag_id="a" drop_axis="vertical" on_drag_start={:a} on_drop={:on_a}></item>
             </list>
             """)
  end

  test "a button is followed by its id, and says so" do
    assert_raise RefusedError, ~r/on_focus on a button without an id/, fn ->
      Tree.encode(~HOB"<button on_focus={:a}>a</button>")
    end
  end

  test "places of ranges are refused without any ranges" do
    surface = fn attrs ->
      attrs = [id: "text", buffer: %Hob.Text.Buffer{ref: make_ref()}, on_geometry: :a] ++ attrs
      %Element{type: :text_surface, attrs: attrs}
    end

    assert_raise RefusedError, ~r/on_geometry on a text_surface without geometry_ranges/, fn ->
      Tree.encode(surface.([]))
    end

    # There may be none just now, as when nothing is found.
    assert %{type: :text_surface} = Tree.encode(surface.(geometry_ranges: []))
  end
end

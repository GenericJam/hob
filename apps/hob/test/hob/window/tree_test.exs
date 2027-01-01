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

  test "the outermost element fills the window, unless it has a size of its own" do
    sides = fn root ->
      style = Tree.encode(root).attrs[:style] || []
      {style[:width], style[:height]}
    end

    assigns = %{}
    assert sides.(~HOB(<div />)) == {:full, :full}
    assert sides.(~HOB(<div class="p-4 max-w-md" />)) == {:full, :full}
    assert sides.(~HOB(<scroll />)) == {:full, :full}
    assert sides.(~HOB(<div class="w-[90px]" />)) == {[:px, 90.0], :full}
    assert sides.(~HOB(<div class="h-auto" />)) == {:full, :auto}
    assert sides.(~HOB(<div style={[width: {:px, 90.0}]} />)) == {[:px, 90.0], :full}
    assert sides.(~HOB(<div class="my-4" />)) == {:full, nil}
    assert sides.(~HOB(<div class="absolute inset-0" />)) == {nil, nil}
    assert sides.(~HOB(<button>Save</button>)) == {nil, nil}

    assert %{attrs: %{style: style}} = Tree.encode(~HOB(<div class="w-4 dark:w-auto dark:h-8" />))
    assert {:dark, dark} = List.last(style)
    assert {style[:height], dark[:width], dark[:height]} == {:full, :auto, [:px, 32.0]}

    # The lines of a grid stay together, as they do without the height.
    lines = fn root -> Tree.encode(root).attrs.style[:align_content] end
    assert lines.(~HOB(<div class="grid grid-cols-2" />)) == :start
    assert lines.(~HOB(<div class="flex flex-wrap" />)) == :start
    assert lines.(~HOB(<div class="grid content-between" />)) == :between
    assert lines.(~HOB(<div class="grid h-[90px]" />)) == nil
    assert lines.(~HOB(<div class="flex" />)) == nil

    # Only the outermost one.
    assert %{children: [%{attrs: attrs}]} = Tree.encode(~HOB(<div><div /></div>))
    refute attrs[:style]
  end

  test "a border without a colour has the theme's" do
    colour = fn element -> Tree.encode(element).attrs[:style][:border_color] end
    assigns = %{}
    themed = colour.(~HOB(<div class="border-border" />))

    assert themed == [:theme, :border, 100]

    for class <- ~w(border border-2 border-b border-x-4 border-t-[3px]),
        assigns = %{class: class},
        do: assert(colour.(~HOB(<div class={@class} />)) == themed)

    assert colour.(~HOB(<div class="border-b border-red-500" />)) ==
             colour.(~HOB(<div class="border-red-500" />))

    # No border, and a control, which has a colour of its own.
    refute colour.(~HOB(<div class="p-2 border-0" />))

    refute colour.(%Element{
             type: :ui_button,
             attrs: [id: "a", style: [border_width: {:px, 1.0}]]
           })

    refute colour.(~HOB(<div />))
  end

  test "in the light and in the dark each by itself, and `dark` stays the last" do
    styles = fn class ->
      assigns = %{class: class}
      style = Tree.encode(~HOB(<div class={@class} />)).attrs.style
      assert {:dark, dark} = List.last(style)
      {style[:border_color], dark[:border_color]}
    end

    themed = [:theme, :border, 100]
    assert styles.("border dark:bg-black") == {themed, themed}
    assert styles.("dark:border") == {nil, themed}
    assert {^themed, red} = styles.("border dark:border-red-500")
    assert {^red, ^red} = styles.("border border-red-500 dark:p-2")
  end

  test "an event no window hears of is refused, however deep it is" do
    refused = [
      {[type: :div, attrs: ["phx-hit-test": "moved"]],
       ~r/phx-hit-test on a div: .*never sends it/},
      {[type: :div, attrs: ["phx-hold": "moved"]],
       ~r/phx-hold on a div: .*no event of that name/},
      {[type: :div, attrs: ["phx-scroll": "moved"]], ~r/phx-scroll on a div: .*never sends it/},
      {[type: :div, attrs: [on_pointer: :a]], ~r/on_pointer on a div without an id/},
      {[type: :scroll, attrs: [on_bounds: :a]], ~r/on_bounds on a scroll without an id/},
      {[type: :button, attrs: [on_press: :a]], ~r/on_press on a button: .*no event of that name/},
      {[type: :text, attrs: [on_click: :a]], ~r/on_click on a text: .*never sends it/},
      {[type: :div, attrs: [on_change: :a]], ~r/on_change on a div: .*never sends it/},
      {[type: :div, attrs: [on_submit: :a]], ~r/on_submit on a div: .*never sends it/}
    ]

    for {element, message} <- refused,
        do: assert_raise(RefusedError, message, fn -> Tree.encode(nested(element)) end)

    assert %{type: :div} = Tree.encode(nested(type: :div, attrs: ["phx-scroll": nil]))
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
      Tree.encode(nested(type: :div, attrs: [id: "row", on_drag_enter: :row]))
    end
  end

  test "a picture goes by its handle, and may be missing yet" do
    picture = %Hob.Picture{width: 2, height: 1, handle: make_ref()}
    assigns = %{page: picture}
    element = ~HOB|<div id="row" drag_image={assigns.page}><img raster={assigns.page} /></div>|

    assert %{attrs: %{drag_image: shown}, children: [%{attrs: %{raster: shown}}]} =
             Tree.encode(element)

    assert shown == Hob.Picture.to_payload(picture)
    assert %{__type__: :picture, name: "#Hob.Picture<2x1>"} = shown
    assert %{attrs: %{drag_image: ^shown}} = Tree.encode(~HOB|<item drag_image={@page}></item>|)
    assert %{type: :img} = Tree.encode(~HOB"<img raster={nil} />")

    assert_raise ArgumentError, ~r/drag_image/, fn ->
      Tree.encode(~HOB|<div id="row" drag_image={7}></div>|)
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

  # Made by hand: a template with such an attribute doesn't compile.
  defp nested(fields), do: %Element{type: :div, children: [struct!(Element, fields)]}
end

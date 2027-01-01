defmodule Hob.Event.TagTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.Event.Tag
  alias Hob.Window.Tree

  property "any tag comes back as it was, with its kind, and travels as text" do
    check all tag <- term(), kind <- member_of(Tag.kinds()) do
      name = Tag.encode(kind, tag)
      assert String.valid?(name)
      assert Tag.decode(name) === {kind, tag}
    end
  end

  test "a tag may be a path in any encoding, a process or a function" do
    for tag <- [
          <<255, 0, "caf", 233>>,
          self(),
          make_ref(),
          &String.length/1,
          [1 | 2],
          Tag.encode(:click, 1)
        ] do
      assert Tag.decode(Tag.encode(:click, tag)) === {:click, tag}
    end
  end

  test "on_ and the kind is its attribute" do
    for {on, name} <- Tag.names() do
      assert "on_" <> kind = Atom.to_string(on)
      kind = String.to_existing_atom(kind)
      assert kind in Tag.kinds()
      assert Tag.attribute(name) == on

      assert Tag.put_names([{on, :a}], :div) == [
               {Tag.native_name(on, :div), Tag.encode(kind, :a)}
             ]
    end
  end

  test "dropping and copying have another native name on some elements" do
    for {type, on, name} <- [
          {:div, :on_drop, :"phx-item-drop"},
          {:ui_drop_target, :on_drop, :"phx-drop"},
          {:ui_drop_target, :on_drag_over, :"phx-drag-move"},
          {:ui_button, :on_copy, :"phx-clipboard-write"},
          {:ui_code_viewer, :on_copy, :"phx-copy"},
          {:ui_button, :on_click, :"phx-click"}
        ] do
      assert [{^name, _encoded}] = Tag.put_names([{on, :a}], type)
    end
  end

  test "on_click and on_change are the events of an element, whatever the tag" do
    assigns = %{path: <<255>>}

    payload =
      ~HOB"""
      <div on_click={{:open, assigns.path}}>
        <text_input id="name" value="" on_change={:name} />
        <button on_click="save">Save</button>
        <button on_click={nil}>Nothing</button>
      </div>
      """
      |> Tree.encode()

    assert tag(payload, :"phx-click") == {:click, {:open, <<255>>}}
    refute Map.has_key?(payload.attrs, :on_click)

    assert [name, save, nothing] = payload.children
    assert tag(name, :"phx-change") == {:change, :name}
    assert tag(save, :"phx-click") == {:click, "save"}
    assert nothing.attrs == %{}
  end

  test "a window is told that it writes on_click" do
    for {type, attrs} <- [
          div: ["phx-click": "a"],
          ui_button: ["phx-click": "a"],
          div: ["phx-click": "a", on_click: :b]
        ] do
      assert_raise Element.RefusedError,
                   "phx-click on a #{type}: in a Hob.Window write on_click={...}",
                   fn -> Tree.encode(%Element{type: type, attrs: attrs}) end
    end
  end

  test "a Hob.View is told that tags aren't for it" do
    element = ~HOB"<div><button on_click={:save}>Save</button></div>"

    assert_raise ArgumentError, ~r/is for a Hob.Window; a Hob.View takes phx-click/, fn ->
      Element.to_payload(element)
    end
  end

  defp tag(payload, event), do: payload.attrs |> Map.fetch!(event) |> Tag.decode()
end

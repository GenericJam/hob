defmodule Hob.Event.TagTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.Event.Tag
  alias Hob.Window.Tree

  property "any tag comes back as it was, and travels as text" do
    check all tag <- term() do
      name = Tag.encode(tag)
      assert String.valid?(name)
      assert Tag.decode(name) === tag
    end
  end

  test "a tag may be a path in any encoding, a process or a function" do
    for tag <- [
          <<255, 0, "caf", 233>>,
          self(),
          make_ref(),
          &String.length/1,
          [1 | 2],
          Tag.encode(1)
        ] do
      assert Tag.decode(Tag.encode(tag)) === tag
    end
  end

  test "a name that is no tag is its own" do
    for name <- ["save", "", "hob-tag:save"], do: assert(Tag.decode(name) == name)
  end

  test "on_click and on_change are the events of an element, whatever the tag" do
    assigns = %{path: <<255>>}

    payload =
      ~HOB"""
      <div on_click={{:open, assigns.path}}>
        <text_input id="name" value="" on_change={:name} />
        <button on_click="save">Save</button>
        <button phx-click="old">Old</button>
        <button on_click={nil}>Nothing</button>
      </div>
      """
      |> Tree.encode()

    assert tag(payload, :"phx-click") == {:open, <<255>>}
    refute Map.has_key?(payload.attrs, :on_click)

    assert [name, save, old, nothing] = payload.children
    assert tag(name, :"phx-change") == :name
    assert tag(save, :"phx-click") == "save"
    assert old.attrs == %{"phx-click": "old"}
    assert nothing.attrs == %{}
  end

  test "an element can't have both" do
    element = %Element{type: :div, attrs: ["phx-click": "a", on_click: :b]}

    assert_raise Element.RefusedError, ~r/both on_click and phx-click/, fn ->
      Tree.encode(element)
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

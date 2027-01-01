defmodule Hob.Element.NameTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Element
  alias Hob.Element.Name
  alias Hob.Element.RefusedError
  alias Hob.Event.Tag
  alias Hob.ShownText
  alias Hob.Text.Position
  alias Hob.Text.Range
  alias Hob.Text.RichRun
  alias Hob.Window.Tree
  alias Hob.Window.Written

  @cafe <<"caf", 233, ".jpg">>

  property "any bytes come back as they were, and travel as text without a zero byte" do
    check all name <- name() do
      text = Name.encode(name)
      assert ShownText.plain?(text)
      assert Name.decode(text) == name

      if ShownText.plain?(name) and not String.starts_with?(name, "\\x:"),
        do: assert(text == name)
    end
  end

  property "no two names travel as the same text" do
    check all names <- uniq_list_of(name(), min_length: 2, max_length: 6) do
      assert names |> Enum.map(&Name.encode/1) |> Enum.uniq() |> length() == length(names)
    end
  end

  test "a person can read it" do
    assert Name.encode(@cafe) == "\\x:caf\\xE9.jpg"
    assert Name.encode(<<"a\\", 0, "é">> <> <<255>>) == "\\x:a\\\\\\x00é\\xFF"
    assert Name.encode("a\\xE9") == "a\\xE9"
    # Somebody looking for an element can have copied it from the inspector.
    assert Name.readable(@cafe) == Name.encode(@cafe)
    assert Name.readable(Name.encode(@cafe)) == Name.encode(@cafe)
  end

  # Every place of a name in an element, and what of it is no name.
  property "a window's tree has any bytes as names, and gives back what its author wrote" do
    check all name <- filter(name(), &(&1 != "")) do
      run = RichRun.new(Range.new(Position.new(0, 0), Position.new(0, 1)), link: name)

      for {type, attrs} <- [
            {:div, id: "a", drag_id: name},
            {:item, id: name},
            {:ui_tree, id: "a", expanded: ["b", name], selected: name},
            {:ui_select, id: "a", value: name, options: [%{value: name, label: "b"}]},
            {:ui_rich_text, id: "a", text: "b", runs: [run]}
          ] do
        element = %Element{type: type, attrs: attrs}
        tree = Tree.encode(element)
        written = Written.tree(tree).attrs
        for {key, value} <- attrs, key != :runs, do: assert(written[key] == value)
        if type == :ui_rich_text, do: assert([%{link: ^name}] = written.runs)

        unless ShownText.plain?(name),
          do:
            assert_raise(RefusedError, ~r/In a Hob.Window/, fn -> Element.to_payload(element) end)
      end
    end
  end

  test "a field's value is a text, and two names that look alike are two IDs" do
    field = %Element{type: :text_input, attrs: [id: "a", value: "\\x:b"]}
    assert Tree.encode(field).attrs.value == "\\x:b"

    rows = for id <- [@cafe, "\\x:caf\\xE9.jpg"], do: %Element{type: :item, attrs: [id: id]}
    assert %{children: [one, other]} = Tree.encode(%Element{type: :list, children: rows})
    assert one.attrs.id != other.attrs.id

    assert_raise ArgumentError, ~r/duplicate/, fn ->
      Tree.encode(%Element{type: :list, children: [hd(rows), hd(rows)]})
    end
  end

  test "only an event that brings a name has it turned back" do
    change = fn type -> Tag.put_names([on_change: :a], type)[:"phx-change"] end
    text = Name.encode(@cafe)

    for type <- [:ui_select, :ui_combobox, :ui_radio_group, :ui_tabs, :ui_virtual_list, :ui_tree] do
      assert Tag.decode(change.(type)) == {:change, :a}
      assert Name.given(:change, change.(type), text) == @cafe
    end

    assert Name.given(:change, change.(:ui_accordion), ["a", text]) == ["a", @cafe]
    assert Name.given(:change, change.(:ui_select), nil) == nil

    # What somebody typed or pasted stays, whatever it looks like.
    for type <- [:ui_input, :text_input],
        do: assert(Name.given(:change, change.(type), text) == text)

    for kind <- [:submit, :search],
        do: assert(Name.given(kind, Tag.encode(kind, :a), text) == text)

    for kind <- [:select, :activate, :toggle, :sort, :link],
        do: assert(Name.given(kind, Tag.encode(kind, :a), text) == @cafe)

    assert Name.given(:cell_change, Tag.encode(:cell_change, :a), [text, "b"]) == [@cafe, "b"]
    drop = Tag.encode(:drop, :a)

    assert Name.given(:drop, drop, %{drag_id: text, side: :after}) == %{
             drag_id: @cafe,
             side: :after
           }

    assert Name.given(:drop, drop, %{paths: [text]}) == %{paths: [text]}
  end

  # Most random bytes are no text at all, and hardly any look like one that travels.
  defp name do
    part =
      one_of([
        string(:printable),
        binary(max_length: 3),
        member_of(["\\", "\\x", "\\xE9", "\\x:"])
      ])

    gen all start <- member_of(["", "", "\\x:"]), parts <- list_of(part, max_length: 6) do
      IO.iodata_to_binary([start | parts])
    end
  end
end

defmodule Hob.Template.ShapesTest do
  # What an attribute or a child takes, and what is said about anything else.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element

  describe "class" do
    test "takes a list, nested, and leaves out nil and false" do
      assigns = %{on: true, off: false, none: nil}

      list = ~HOB"""
      <div class={["p-4", @on && "bg-red-500", @off && "m-4", @none, ["flex", ["gap-2", nil]]]} />
      """

      assert Element.to_payload(list) ==
               Element.to_payload(~HOB(<div class="p-4 bg-red-500 flex gap-2" />))
    end

    test "that holds nothing is no class" do
      for class <- [nil, false, "", [], [nil, [false]]] do
        assert Element.to_payload(~HOB(<div class={class} />)).attrs == %{}
      end
    end

    test "stands beside a style" do
      element = ~HOB(<div class={["p-4", "opacity-50"]} style={[opacity: 1.0]} />)
      assert [padding: [:px, 16.0], opacity: 1.0] = Element.to_payload(element).attrs.style
      assert Element.to_payload(~HOB(<div class={["p-4"]} style={nil} />)).attrs.style != []
    end

    test "raises by name for anything else, however deep" do
      for class <- [true, :flex, 5, ~c"p-4", %{"p-4" => true}, ["p-4", ["flex", :gap]]] do
        error =
          assert_raise ArgumentError, fn -> Element.to_payload(~HOB(<div class={class} />)) end

        assert error.message =~ "div :class must be text, or a list of text"
        assert error.message =~ inspect(class)
      end
    end

    property "in a list means what it means written in one text" do
      names = member_of(["p-4", "flex", "gap-2 m-1", "bg-red-500", "opacity-50", "nonsense"])
      leaf = one_of([names, constant(nil), constant(false)])

      check all(class <- list_of(tree(leaf, &list_of(&1, max_length: 4)), max_length: 6)) do
        text = class |> List.flatten() |> Enum.filter(&is_binary/1) |> Enum.join(" ")
        assert Hob.Tailwind.normalize(class) == Hob.Tailwind.normalize(text)
      end
    end
  end

  describe "an attribute of a lowercase tag" do
    test "with a value of the wrong shape raises" do
      wrong = [
        {[id: 1.5], ~r/div :id must be a non-empty string or an integer; write .*got: 1.5/},
        {[id: :five], ~r/div :id must be a non-empty string or an integer/},
        {[id: {:row, 5}], ~r/div :id must be a non-empty string or an integer/},
        {[title: :save], ~r/div :title must be a string; got: :save/},
        {["phx-click": :save], ~r/div :phx-click must be a non-empty string; got: :save/},
        {[style: "p-4"], ~r/div :style must be a keyword list or a map; got: "p-4"/},
        {[drop_axis: "up"], ~r/div :drop_axis must be one of/}
      ]

      for {attrs, message} <- wrong do
        assert_raise ArgumentError, message, fn ->
          Element.to_payload(%Element{type: :div, attrs: attrs})
        end
      end
    end

    test "that is an id may be an integer, and is its text" do
      for tag <- [:div, :text, :img, :button] do
        element = %Element{type: tag, attrs: [id: 5]}
        assert %{attrs: %{id: "5"}} = Element.to_payload(element)
      end

      assert_raise ArgumentError, ~r/duplicate Hob component id "5"/, fn ->
        Element.to_payload(~HOB(<div><text id={5}>a</text><text id="5">b</text></div>))
      end
    end

    test "that hob doesn't know raises, with the nearest it knows" do
      assert_raise ArgumentError, ~r/div received unsupported attributes: :colour$/, fn ->
        Element.to_payload(~HOB(<div colour="red" />))
      end

      assert_raise ArgumentError, ~r/:tilte; did you mean :title\?/, fn ->
        Element.to_payload(~HOB(<div tilte="Hello" />))
      end

      assert_raise Element.RefusedError, ~r/phx-clik/, fn ->
        Element.to_payload(~HOB(<div phx-clik="save" />))
      end
    end

    test "that is nil isn't there, and a style may be a map" do
      assert %{attrs: attrs} =
               Element.to_payload(
                 ~HOB(<div title={nil} phx-click={nil} style={%{opacity: 0.5}} />)
               )

      assert attrs.style == [opacity: 0.5]
    end

    test "written without a value is true" do
      assert ~HOB(<div accessibility_disabled />).attrs == [accessibility_disabled: true]
    end

    test "can't be spread" do
      assert_raise CompileError, ~r/doesn't take {...} among the attributes/, fn ->
        Hob.Template.compile("<div {@rest} />", __ENV__)
      end
    end
  end

  describe "a child" do
    test "may be text, a number or an atom, and nil is nothing" do
      assigns = %{none: nil, count: 3, price: 1.5}

      assert Element.to_payload(~HOB(<text>{@none}{@count}{@price}{:ok}</text>)).children ==
               ["3", "1.5", "ok"]
    end

    test "after another on the same line keeps the space between them, if both are text" do
      assigns = %{first: "Ada", last: "Lovelace", none: nil, icon: %Element{type: :text}}

      assert ~HOB(<text>{@first} {@last}</text>).children == ["Ada", " ", "Lovelace"]
      assert ~HOB(<text>{@first} {@none} {@last}</text>).children == ["Ada", nil, "Lovelace"]

      assert ~HOB(<text>{@first} <%!-- and --%> {@last}</text>).children == [
               "Ada",
               " ",
               "Lovelace"
             ]

      assert ~HOB(<text>{@icon} {@last}</text>).children == [assigns.icon, "Lovelace"]
      assert ~HOB(<div>{@first} {@last}</div>).children == ["Ada", "Lovelace"]
    end

    test "that can't be shown raises and says what to write" do
      for value <- [%{a: 1}, ~D[2026-12-31], {:a, 1}] do
        assert_raise ArgumentError, ~r/turn anything else into text, as with to_string\/1/, fn ->
          Element.to_payload(~HOB(<text>{value}</text>))
        end
      end
    end
  end
end

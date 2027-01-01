defmodule Hob.Template.ShapesTest do
  # What an attribute or a child takes, and what is said about anything else.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element

  defmodule Row do
    def row(assigns), do: ~HOB(<div>{@children}</div>)
  end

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

    test "goes with every style, which wins as in HTML" do
      styles = %{none: nil, empty: [], keyword: [opacity: 0.5], map: %{opacity: 0.5}}

      for class <- [:absent, "opacity-25 flex", ["opacity-25", "flex"], nil, []],
          {kind, style} <- [{:absent, nil} | Map.to_list(styles)] do
        assigns = %{class: class, style: style}

        element =
          case {class, kind} do
            {:absent, :absent} ->
              ~HOB(<div />)

            {:absent, _given} ->
              ~HOB(<div style={@style} />)

            {text, :absent} when is_binary(text) ->
              ~HOB(<div class="opacity-25 flex" />)

            {text, _given} when is_binary(text) ->
              ~HOB(<div class="opacity-25 flex" style={@style} />)

            {_dynamic, :absent} ->
              ~HOB(<div class={@class} />)

            {_dynamic, _given} ->
              ~HOB(<div class={@class} style={@style} />)
          end

        wanted =
          if(class in [:absent, nil, []], do: %{}, else: %{opacity: 0.25, display: :flex})
          |> Map.merge(Map.new(style || []))

        attrs = Element.to_payload(element).attrs
        assert Map.new(attrs[:style] || []) == wanted, "class #{inspect(class)}, style #{kind}"
        # The native side refuses a tree with a style that is no list.
        assert attrs == %{} or is_list(attrs.style)
      end

      assert %{style: [padding: [:px, 99.0]]} =
               Element.to_payload(~HOB(<div class="p-4" style={[padding: {:px, 99.0}]} />)).attrs

      for {style, kind} <- [
            {"secret", "text"},
            {[1, "secret"], "a list"},
            {[{"padding", "secret"}], "a list"},
            {[:a | "secret"], "a list"},
            {%{"padding" => "secret"}, "a map"}
          ],
          build <- [
            fn style -> ~HOB(<div class="p-4" style={style} />) end,
            fn style -> ~HOB(<div style={style} />) end
          ] do
        error = assert_raise ArgumentError, fn -> style |> build.() |> Element.to_payload() end

        assert error.message =~
                 "style must be a keyword list or a map with atoms as keys; it is #{kind}"
      end
    end

    test "raises by name for anything else, however deep" do
      for {class, kind} <- [
            {true, "a boolean"},
            {:flex, "an atom"},
            {~c"p-4", "an integer"},
            {%{"secret" => true}, "a map"},
            {["p-4", ["flex", {"secret"}]], "a tuple"},
            {["p-4" | "secret"], "a list"}
          ] do
        error =
          assert_raise ArgumentError, fn -> Element.to_payload(~HOB(<div class={class} />)) end

        assert error.message =~ "div :class must be text, or a list of text"
        assert error.message =~ ~s|class={["p-4", @on && "bg-red-500"]}; it has #{kind}|
        refute error.message =~ "secret"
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
        {[id: 1.5], ~r/div :id must be a non-empty string or an integer; write .*it is a float/},
        {[id: :five], ~r/div :id must be a non-empty string or an integer/},
        {[id: {:row, 5}], ~r/div :id must be a non-empty string or an integer/},
        {[title: :save], ~r/div :title must be a string; it is an atom/},
        {["phx-click": :save], ~r/div :phx-click must be a non-empty string; it is an atom/},
        {[style: "p-4"],
         ~r/div :style must be a keyword list or a map with atoms as keys; it is text/},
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

    test "that hob doesn't know is a compile error at its line, before any window has it" do
      wrong = [
        {~S|<div colour="red" />|, "a <div> has no colour. It has accessibility_checked, "},
        {~S|<div tilte={@title} />|, "a <div> has no tilte; did you mean title?"},
        {~S|<div phx-clik="save" />|, "a <div> has no phx-clik; did you mean phx-click?"},
        {~S|<div focus_request={0} />|,
         "a <div> has no focus_request. It is on: <button>, <text_inp"},
        {~S|<text on_click={:a}>a</text>|,
         "a <text> has no on_click. It is on: <button>, <div>, "},
        {~S|<div data-testid="a" />|, "A test finds an element by its id"},
        {~S|<div aria-label="Close" />|, "In place of aria-* there are accessibility_role, "},
        {~S|<div phx-value-item-id={5} />|, "on_click={{:open, @item_id}}"},
        {~S|<div phx-value-id={5} />|,
         ~S|on_click={{:open, @id}} in a Hob.Window, phx-click={"open:#{@id}"}|}
      ]

      for {source, message} <- wrong do
        error =
          assert_raise CompileError, fn ->
            Hob.Template.compile("<div>\n  #{source}\n</div>", outside(__ENV__), line: 10)
          end

        assert error.line == 11
        assert error.description =~ message
      end
    end

    test "that hob doesn't know raises in an element made by hand" do
      assert_raise ArgumentError, "a <div> has no tilte; did you mean title?", fn ->
        Element.to_payload(%Element{type: :div, attrs: [tilte: "a"]})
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
        Hob.Template.compile("<div {@rest} />", outside(__ENV__))
      end
    end
  end

  describe "a comment of HTML" do
    test "draws nothing, whatever stands in it" do
      assigns = %{a: "a", on: false}

      assert ~HOB(<text>a<!-- {@x} <b> it's -->b</text>).children == ["ab"]
      assert ~HOB(<text>{@a} <!-- one --><!-- two\n --> b</text>).children == ["a ", "b"]
      assert ~HOB(<text>a<!-- <%= @gone %> -- > -->b</text>).children == ["ab"]
      assert ~HOB(<text><!-- a --></text>).children == []

      assert %Element{children: [%Element{children: ["else"]}]} =
               ~HOB"""
               <!-- before the root -->
               <div>
                 <text :if={@on}>if</text>
                 <!-- between the two -->
                 <text :else>else</text>
               </div>
               """
    end

    test "is text in an expression and in an attribute" do
      assert %Element{attrs: [title: "<!-- a -->"], children: ["<!-- b -->"]} =
               ~HOB(<div title="<!-- a -->">{"<!-- b -->"}</div>)
    end
  end

  describe "an entity" do
    test "is its character in text and in a quoted attribute, and is decoded once" do
      element =
        ~HOB(<div title="&quot;a&quot; &amp; &#39;b&apos;">1 &lt; 2 &gt;&nbsp; &amp;lt;</div>)

      assert element.attrs == [title: ~s("a" & 'b')]
      assert element.children == ["1 < 2 >\u00A0 &lt;"]
      assert ~HOB(<text>&lt;!-- a --&gt;</text>).children == ["<!-- a -->"]
    end

    test "stays as written in an expression, and so does one that hob doesn't know" do
      assigns = %{text: "&lt;"}
      assert ~HOB(<text>{@text}{"&amp;"}</text>).children == ["&lt;", "&amp;"]
      assert ~HOB(<div title={"&amp;"}>AT&T &copy; &lt</div>).attrs == [title: "&amp;"]
      assert ~HOB(<div>AT&T &copy; &lt</div>).children == ["AT&T &copy; &lt"]
    end
  end

  describe "white space between two parts" do
    test "is one space, across lines too, and none at the ends" do
      assigns = %{first: "Ada", last: "Lovelace", none: nil, empty: ""}

      same = [
        ~HOB(<text>{@first} {@last}</text>),
        ~HOB(<text> {@first}   {@none} {@empty} {@last} </text>),
        ~HOB(<text>{@first} <%!-- and --%> {@last}</text>),
        ~HOB(<text><template>{@first} </template>{@last}</text>),
        ~HOB(<text><template>{@first} {@last}</template></text>),
        ~HOB(<text>{@first} <template :if={@none}>no</template> Lovelace</text>),
        ~HOB"""
        <text>
          {@first}
          {@last}
        </text>
        """,
        ~HOB"""
        <text>
          Ada
          Lovelace
        </text>
        """
      ]

      for element <- same, do: assert(Enum.join(element.children) == "Ada Lovelace")
      assert ~HOB(<text>{@first}{@last}</text>).children == ["Ada", "Lovelace"]
    end

    test "beside an element is nothing, but in a <text> and a <span>" do
      assigns = %{a: "Ada", icon: %Element{type: :img}, items: [1, 2], none: nil}

      for element <- [
            ~HOB(<div>{@a} <img /> {@a}</div>),
            ~HOB(<div>{@a} {@icon} {@a}</div>),
            ~HOB(<div>Ada <img /> Ada</div>),
            ~HOB(<Hob.Template.ShapesTest.Row.row>{@a} {@icon} {@a}</Hob.Template.ShapesTest.Row.row>),
            ~HOB(<scroll>{@a} <template><img /> </template>{@a}</scroll>),
            ~HOB"""
            <div>
              {@a}
              {@none}
              <img />
              {@a}
            </div>
            """
          ] do
        assert ["Ada", %Element{type: :img}, "Ada"] = element.children
      end

      assert ["Ada ", %Element{}, " Ada"] = ~HOB(<text>{@a} {@icon} {@a}</text>).children
      assert ["Ada ", %Element{}, " and"] = ~HOB(<span>Ada <span>b</span> and</span>).children

      assert [%Element{}, %Element{}] =
               ~HOB(<div> <text :for={_item <- @items}>a</text> </div>).children
    end

    test "is no child of its own" do
      assigns = %{first: "Ada", last: "Lovelace"}
      assert ~HOB(<div>{@first} {@last}</div>).children == ["Ada ", "Lovelace"]
    end

    test "that an expression gives stays as it is" do
      assigns = %{code: "a  b\n  c "}
      assert ~HOB(<text>{@code}</text>).children == ["a  b\n  c "]
      assert ~HOB(<text>{"Ada "}{"Lovelace"}</text>).children == ["Ada ", "Lovelace"]
    end

    property "reads as HTML does" do
      space = member_of([" ", "\n", "  \n\t"])
      word = string(?a..?z, min_length: 1, max_length: 4)

      part =
        one_of([
          map(word, &{&1, &1}),
          map(space, &{&1, &1}),
          map(word, &{"{" <> inspect(&1) <> "}", &1}),
          member_of([{"{nil}", ""}, {~S({""}), ""}, {"<%!-- c --%>", ""}]),
          map({space, word}, fn {space, word} ->
            {"<template>" <> space <> word <> "</template>", space <> word}
          end)
        ])

      check all(parts <- list_of(part, min_length: 1, max_length: 8)) do
        source = Enum.map_join(parts, &elem(&1, 0))
        wanted = parts |> Enum.map_join(&elem(&1, 1)) |> String.split() |> Enum.join(" ")
        code = "import Hob.Template; ~HOB|<text>#{source}</text>|"
        assert {%Element{children: children}, _binding} = Code.eval_string(code)
        assert Enum.join(children) == wanted
        assert Hob.Template.Text.join(children) == wanted
      end
    end
  end

  describe "a child" do
    test "may be text, a number or an atom, and nil is nothing" do
      assigns = %{none: nil, count: 3, price: 1.5}

      assert Element.to_payload(~HOB(<text>{@none}{@count}{@price}{:ok}</text>)).children ==
               ["3", "1.5", "ok"]
    end

    test "that can't be shown raises and says what to write" do
      for value <- [%{a: 1}, ~D[2026-12-31], {:a, 1}] do
        assert_raise ArgumentError, ~r/turn anything else into text, .*; it is a /, fn ->
          Element.to_payload(~HOB(<text>{value}</text>))
        end
      end
    end
  end

  # No module: an async test may run while its own is still being closed, and a template looks into it.
  defp outside(env), do: %{env | module: nil}
end

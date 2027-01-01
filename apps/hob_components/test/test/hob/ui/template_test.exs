defmodule Hob.UI.TemplateTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.UI
  alias Hob.UI.Overlay

  describe "text between the tags" do
    test "is the label of every control that shows one" do
      assigns = %{count: 3, first: "Ada", last: "Lovelace", none: nil}

      controls = [
        ~HOB(<UI.button id="a">Add {@count} rows{@none}</UI.button>),
        ~HOB(<UI.checkbox id="a" phx-change="c">Add {@count} rows</UI.checkbox>),
        ~HOB(<UI.switch id="a" phx-change="c"><text>Add {@count}</text> rows</UI.switch>),
        ~HOB(<UI.sidebar_item id="a">{"Add #{@count} rows"}</UI.sidebar_item>),
        ~HOB(<UI.table_column id="a"><%= "Add" %> {@count} rows</UI.table_column>),
        ~HOB"""
        <UI.separator id="a">
          Add
          {@count} rows
        </UI.separator>
        """
      ]

      for control <- controls do
        assert %{attrs: %{label: "Add 3 rows"}, children: []} = Element.to_payload(control)
      end

      name = ~HOB(<UI.button id="a">{@first} {@last}</UI.button>)
      assert %{attrs: %{label: "Ada Lovelace"}} = Element.to_payload(name)
    end

    test "is refused beside a label, and beside elements" do
      assigns = %{label: "Save"}

      assert_raise ArgumentError, ~r/Hob.UI.button\/1 has a label and text between/, fn ->
        ~HOB(<UI.button id="a" label={@label}>Save</UI.button>)
      end

      assert_raise ArgumentError,
                   ~r/takes its label from plain text .* write label=/,
                   fn ->
                     ~HOB(<UI.button id="a"><img label="Disk" />Save</UI.button>)
                   end

      assert_raise ArgumentError,
                   ~r/ui_button :label must be a non-empty string; it is nil/,
                   fn ->
                     ~HOB(<UI.button id="a">{nil}</UI.button>)
                   end

      assert %{attrs: %{label: "Save"}, children: [%{type: :img}]} =
               Element.to_payload(
                 ~HOB(<UI.button id="a" label="Save"><img label="Disk" /></UI.button>)
               )
    end

    test "says what is wrong when there is none, or only styled text" do
      assigns = %{}

      assert_raise ArgumentError, ~r/has empty text between its tags, and needs a label/, fn ->
        ~HOB(<UI.button id="a">{""}</UI.button>)
      end

      assert_raise ArgumentError, ~r/such as a <text> with a class; write label= and put/, fn ->
        ~HOB(<UI.button id="a"><text class="font-bold">Save</text></UI.button>)
      end

      assert_raise ArgumentError,
                   "Hob.UI.button/1 takes text between its tags; it has a tuple",
                   fn ->
                     ~HOB(<UI.button id="a">{{"secret"}}</UI.button>)
                   end

      # `label=""` is no label.
      assert %{attrs: %{label: "Text"}} =
               Element.to_payload(~HOB(<UI.separator id="s" label="">Text</UI.separator>))
    end

    test "has one space where the template has white space, in a menu's item as well" do
      assigns = %{first: "Ada", last: "Lovelace", none: nil}

      assert %{children: [_trigger | items]} =
               Element.to_payload(~HOB"""
               <Overlay.dropdown_menu id="m" label="Names">
                 <:trigger>Open</:trigger>
                 <:item value="a">
                   {@first}
                   {@last}
                 </:item>
                 <:item value="b">{@first} {@none} {@last}</:item>
                 <:item value="c"><text>Ada</text> <text>Lovelace</text></:item>
               </Overlay.dropdown_menu>
               """)

      labels = [
        ~HOB(<UI.button id="a"><text>Ada</text> <text>Lovelace</text></UI.button>),
        ~HOB(<UI.button id="a"><template>{@first} {@last}</template></UI.button>)
      ]

      for control <- items ++ Enum.map(labels, &Element.to_payload/1),
          do: assert(control.attrs.label == "Ada Lovelace")
    end

    # Text that stands in the template is a compile error.
    test "is refused by a control that would not show it" do
      assigns = %{text: "Ada"}

      assert_raise ArgumentError, ~r/Hob.UI.input\/1 shows nothing that stands between/, fn ->
        ~HOB(<UI.input id="a" label="Name" phx-change="c">{@text}</UI.input>)
      end

      assert_raise ArgumentError, ~r/Hob.UI.paint\/1 shows nothing that stands between/, fn ->
        ~HOB(<UI.paint id="p" commands={[]}>{@text}</UI.paint>)
      end

      assert_raise ArgumentError, ~r/Hob.UI.switch\/1 shows nothing that stands between/, fn ->
        ~HOB(<UI.switch id="a" label="On" phx-change="c"><img label="Disk" /></UI.switch>)
      end
    end
  end

  test "an id may be an integer on every control, and is its text" do
    trigger = [%Hob.Template.Component.Slot{children: ["Open"]}]
    items = [%Hob.Template.Component.Slot{attrs: [value: "a"], children: ["A"]}]
    menu = %{id: 1, label: "More", trigger: trigger, item: items}

    controls = [
      UI.button(%{id: 1, label: "Add"}),
      UI.input(%{id: 1, label: "Name", "phx-change": "c"}),
      UI.code_line(%{id: 1, text: "a"}),
      UI.tree_item(%{id: 1}),
      UI.edge_fade(%{id: 1, edges: [:top]}),
      Overlay.dropdown_menu(menu),
      UI.virtual_list(%{
        id: 1,
        label: "Notes",
        selected: "7",
        children: [UI.virtual_list_item(%{id: 7}), UI.virtual_list_item(%{id: 8})]
      })
    ]

    for control <- controls, do: assert(%{attrs: %{id: "1"}} = Element.to_payload(control))

    for id <- [1.5, :one, {:row, 1}, nil, ""],
        build <- [&UI.button/1, &Overlay.dropdown_menu/1] do
      assert_raise ArgumentError, ~r/:id .*non-empty string or an integer/, fn ->
        build.(%{menu | id: id})
      end
    end

    assert_raise ArgumentError, ~r/item IDs must be unique|unique/, fn ->
      UI.virtual_list(%{
        id: "l",
        label: "Notes",
        children: [UI.virtual_list_item(%{id: 7}), UI.virtual_list_item(%{id: "7"})]
      })
    end
  end

  test "an attribute that names an id takes an integer as well" do
    row = &UI.virtual_list_item(%{id: &1})
    column = UI.table_column(%{id: 3, label: "Name", sortable: true})

    controls = [
      {UI.virtual_list(%{
         id: 1,
         label: "L",
         selected: 7,
         reveal: 8,
         children: [row.(7), row.(8)]
       }), %{selected: "7", reveal: "8"}},
      {UI.data_table(%{
         :id => 1,
         :label => "T",
         :selected_column => 3,
         :sort_column => 3,
         :sort_direction => "ascending",
         :"phx-sort" => "sort",
         :children => [column]
       }), %{selected_column: "3", sort_column: "3"}},
      {UI.tree_item(%{id: 2, parent_id: 1, level: 2}), %{parent_id: "1"}},
      {UI.accordion(%{
         :id => 1,
         :expanded => [5],
         :"phx-change" => "c",
         :children => [UI.accordion_item(%{id: 5, title: "Five"})]
       }), %{expanded: ["5"]}},
      {~HOB(<scroll id={1} scroll_to={9} scroll_request={1} />), %{id: "1", scroll_to: "9"}},
      {~HOB(<div id={1} drag_id={6} />), %{drag_id: "6"}},
      # A button is selected or not.
      {UI.button(%{id: 1, label: "A", selected: true}), %{selected: true}}
    ]

    for {control, ids} <- controls,
        do: assert(Map.take(Element.to_payload(control).attrs, Map.keys(ids)) == ids)
  end

  test "a control used without its import names the module to import" do
    for {tag, module} <- [{"button", "Hob.UI"}, {"dialog", "Hob.UI.Overlay"}] do
      source = """
      defmodule Hob.UI.TemplateTest.NoImport do
        import Hob.Template, only: [sigil_HOB: 2]
        def render(_assigns), do: ~HOB(<.#{tag} id="a" />)
      end
      """

      assert_raise CompileError, ~r/#{module} has one: write import #{module}$/, fn ->
        Code.compile_string(source)
      end
    end
  end
end

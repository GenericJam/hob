defmodule Hob.UI.TemplateTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.UI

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
      assigns = %{}

      assert_raise ArgumentError, ~r/Hob.UI.button\/1 has a label and text between/, fn ->
        ~HOB(<UI.button id="a" label="Save">Save</UI.button>)
      end

      assert_raise ArgumentError,
                   ~r/either text between its tags, as its label, or elements/,
                   fn ->
                     ~HOB(<UI.button id="a"><img label="Disk" />Save</UI.button>)
                   end

      assert_raise ArgumentError, ~r/ui_button :label must be a non-empty string/, fn ->
        ~HOB(<UI.button id="a">{nil}</UI.button>)
      end

      assert %{attrs: %{label: "Save"}, children: [%{type: :img}]} =
               Element.to_payload(
                 ~HOB(<UI.button id="a" label="Save"><img label="Disk" /></UI.button>)
               )
    end

    test "is refused by a control that would not show it" do
      assigns = %{}

      assert_raise ArgumentError, ~r/Hob.UI.input\/1 shows nothing that stands between/, fn ->
        ~HOB(<UI.input id="a" label="Name" phx-change="c">Ada</UI.input>)
      end

      assert_raise ArgumentError, ~r/Hob.UI.switch\/1 shows nothing that stands between/, fn ->
        ~HOB(<UI.switch id="a" label="On" phx-change="c"><img label="Disk" /></UI.switch>)
      end
    end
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

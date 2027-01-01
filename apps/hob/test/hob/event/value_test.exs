defmodule Hob.Event.ValueTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Event.Value
  alias Hob.Text
  alias Hob.Window.Tree
  alias Hob.Window.Written

  defp element(tree), do: tree |> Tree.encode() |> Written.tree()
  defp any, do: %{type: :div, attrs: %{}, children: []}

  defp takes?(element, kind, values),
    do: Enum.reject(values, &(Value.check(kind, element, &1) == {:ok, &1})) == []

  defp refuses?(element, kind, values),
    do: Enum.reject(values, &match?({:error, _sends}, Value.check(kind, element, &1))) == []

  test "a click has the keys held in the order a window has them, and no others" do
    assert Value.check(:click, any(), %{modifiers: [:shift, :primary]}) ==
             {:ok, %{modifiers: [:primary, :shift]}}

    assert refuses?(any(), :click, [
             nil,
             %{},
             %{modifiers: [:bogus]},
             %{modifiers: :shift},
             %{modifiers: [], x: 1}
           ])
  end

  test "text fields give text, of one line unless they take more" do
    assigns = %{}
    line = element(~HOB|<Hob.UI.input id="a" label="A" value="" on_change={:a} on_submit={:b} />|)

    lines =
      element(
        ~HOB|<Hob.UI.input id="a" label="A" value="" multiline={true} submit_policy="newline" on_change={:a} />|
      )

    assert takes?(line, :change, ["", "é"])
    assert refuses?(line, :change, [nil, 1, "a\nb", <<255>>])
    assert takes?(line, :submit, ["a"])
    assert takes?(lines, :change, ["a\nb"])
  end

  test "what is on can be turned off, and nothing else" do
    assigns = %{}
    off = element(~HOB|<Hob.UI.checkbox id="a" label="A" checked={false} on_change={:a} />|)
    on = element(~HOB|<Hob.UI.switch id="a" label="A" checked={true} on_change={:a} />|)

    assert takes?(off, :change, [true])
    assert refuses?(off, :change, [false, "yes", nil])
    assert takes?(on, :change, [false])
    assert refuses?(on, :change, [true])
  end

  test "a choice is one that is offered and enabled" do
    assigns = %{}

    select =
      element(~HOB"""
      <Hob.UI.select
        id="a"
        label="A"
        value="x"
        options={[{"X", "x"}, %{label: "Y", value: "y", disabled: true}]}
        on_change={:a}
      />
      """)

    assert takes?(select, :change, ["x"])
    assert refuses?(select, :change, ["y", "klingon", nil])
    assert takes?(%{select | attrs: Map.put(select.attrs, :cleanable, true)}, :change, [nil])

    menu =
      element(~HOB"""
      <Hob.UI.Overlay.dropdown_menu id="a" label="A" open={true} on_change={:a} on_select={:b}>
        <:trigger><text>Edit</text></:trigger>
        <:item value="copy">Copy</:item>
        <:item value="cut" disabled={true}>Cut</:item>
      </Hob.UI.Overlay.dropdown_menu>
      """)

    assert takes?(menu, :select, ["copy"])
    assert refuses?(menu, :select, ["cut", "paste"])
    assert takes?(menu, :change, [false])
  end

  test "an accordion says which items are open then" do
    assigns = %{}

    accordion =
      element(~HOB"""
      <Hob.UI.accordion id="a" expanded={[]} on_change={:a}>
        <Hob.UI.accordion_item id="one" title="One"><text>1</text></Hob.UI.accordion_item>
        <Hob.UI.accordion_item id="two" title="Two"><text>2</text></Hob.UI.accordion_item>
      </Hob.UI.accordion>
      """)

    assert takes?(accordion, :change, [[], ["one"], ["two"]])
    assert refuses?(accordion, :change, ["one", ["three"], ["one", "two"]])
    many = %{accordion | attrs: Map.put(accordion.attrs, :multiple, true)}
    assert takes?(many, :change, [["one", "two"]])
    assert refuses?(many, :change, [["two", "one"]])
  end

  test "rows, branches, columns and cells are those there are" do
    assigns = %{}

    table =
      element(~HOB"""
      <Hob.UI.data_table id="a" label="A" on_change={:a} on_sort={:b} on_cell_change={:c} on_activate={:d}>
        <Hob.UI.table_column id="name" label="Name" sortable={true} />
        <Hob.UI.table_column id="size" label="Size" />
        <Hob.UI.table_row id="r1"><text>a</text><text>1</text></Hob.UI.table_row>
        <Hob.UI.table_row id="r2" disabled={true}><text>b</text><text>2</text></Hob.UI.table_row>
      </Hob.UI.data_table>
      """)

    for kind <- [:change, :activate] do
      assert takes?(table, kind, ["r1"])
      assert refuses?(table, kind, ["r2", "r3", 1])
    end

    assert takes?(table, :sort, ["name"])
    assert refuses?(table, :sort, ["size", "nope"])
    assert takes?(table, :cell_change, [["r1", "size"]])
    assert refuses?(table, :cell_change, [["r2", "size"], ["r1", "nope"], ["r1"], "r1"])

    tree =
      element(~HOB"""
      <Hob.UI.tree id="a" label="A" on_change={:a} on_toggle={:b}>
        <Hob.UI.tree_item id="dir" branch={true} level={1}><text>dir</text></Hob.UI.tree_item>
        <Hob.UI.tree_item id="file" level={1}><text>file</text></Hob.UI.tree_item>
      </Hob.UI.tree>
      """)

    assert takes?(tree, :toggle, ["dir"])
    assert refuses?(tree, :toggle, ["file"])
  end

  test "a slider gives a float between its ends" do
    assigns = %{}

    slider =
      element(~HOB|<Hob.UI.slider id="a" label="A" value={1} min={0} max={10} on_change={:a} />|)

    for kind <- [:change, :release], do: assert(Value.check(kind, slider, 5) === {:ok, 5.0})
    assert refuses?(slider, :change, [11, -1, "5"])
  end

  test "the others are maps with just these facts" do
    pointer = %{phase: :down, x: 1, y: 2.0, width: 3, height: 4}
    target = %{any() | type: :ui_drop_target}
    revision = %{revision: 3}

    for {element, kind, good, bad} <- [
          {any(), :confirm, %{}, nil},
          {any(), :range, %{first: 0, last: 9}, %{first: 9, last: 0}},
          {any(), :pointer, pointer, [0, 1, 2, 3, 4]},
          {any(), :pointer, pointer, %{pointer | phase: :over}},
          {any(), :bounds, Map.delete(pointer, :phase), pointer},
          {any(), :keydown, %{key: "k"}, "k"},
          {any(), :drag_start, %{drag_id: "a"}, "a"},
          {any(), :drop, %{drag_id: "a", side: :before}, %{drag_id: "a"}},
          {target, :drop, %{paths: [<<255>>], x: 1, y: 2}, %{drag_id: "a", side: :before}},
          {target, :drop, %{refused: :too_large, x: 1, y: 2}, %{paths: ["a"]}},
          {target, :drag_over, %{x: 1, y: 2}, %{paths: [], x: 1, y: 2}},
          {any(), :paste, %{text: nil, paths: []}, "text"},
          {any(), :paste, %{refused: :too_large}, %{refused: "x"}},
          {any(), :file, {:ok, %{name: "a", data: ""}}, "a"},
          {any(), :file, :cancelled, nil},
          {any(), :hit, Map.put(revision, :position, Text.Position.new(0, 0)),
           %{position: 1, revision: 3}},
          {any(), :selection, Map.put(revision, :selections, []), %{selections: []}}
        ] do
      assert takes?(element, kind, [good])
      assert refuses?(element, kind, [bad])
    end
  end
end

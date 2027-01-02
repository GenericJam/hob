defmodule Hob.Maintainer.ControlsPageTest do
  use ExUnit.Case, async: true

  alias Hob.Element
  alias Hob.Event.Tag
  alias Hob.Maintainer.ControlsPage
  alias Hob.Maintainer.Paths
  alias Hob.Template.Component.Slot
  alias Hob.UI
  alias Hob.UI.Overlay

  setup_all do
    page = ControlsPage.generate()

    sections =
      for section <- page |> String.split("\n### ") |> tl(), into: %{} do
        [heading, body] = String.split(section, "\n", parts: 2)
        {heading, body}
      end

    %{page: page, sections: sections}
  end

  test "the page in the package is what the controls are", %{page: page} do
    assert File.read!(Path.join(Paths.root(), ControlsPage.path())) == page,
           "run mix hob.controls"
  end

  # An agent looks for a name, and has to find each one that the compiler takes in a window.
  test "every control has all its attributes, events and slots", %{sections: sections} do
    for {module, tag} <- [{UI, "."}, {Overlay, "Overlay."}],
        {name, control} <- module.__controls__() do
      section = Map.fetch!(sections, "`<#{tag}#{name}>`")
      slots = Enum.flat_map(control.slots, fn {_slot, its} -> its.attributes end)

      for attribute <- control.attributes ++ slots,
          do: assert(section =~ "`#{Tag.attribute(attribute) || attribute}`")

      for {slot, _its} <- control.slots, do: assert(section =~ "Slot `<:#{slot}>`")
      refute section =~ "phx-"
    end
  end

  # A window refuses more than the compiler does, so each is encoded as a window draws it.
  test "a control draws with only what the page calls needed", %{sections: sections} do
    for {name, draw} <- drawn(), name != :icon do
      needed =
        for [_row, attribute] <- Regex.scan(~r/^\| \*\*`(\w+)`\*\*/m, own(sections, name)),
            into: %{},
            do: {String.to_atom(attribute), value(attribute)}

      # An item that can be chosen has to be heard of, which its own row says.
      attributes =
        if name == :dropdown_menu, do: Map.put(needed, :item, disabled: true), else: needed

      assert {name, draw.(attributes)} == {name, :drawn}

      for attribute <- Map.keys(needed) do
        refused = draw.(Map.delete(attributes, attribute))
        assert refused != :drawn, "#{name} draws without #{attribute}"
      end
    end
  end

  # What stands in the generator by hand: what is drawn, and beside it what isn't.
  @edges [
    accordion: {[on_change: :a], []},
    button: {[file_max_bytes: 1], [file_max_bytes: 0]},
    button: {[file_max_bytes: 26_214_400], [file_max_bytes: 26_214_401]},
    button: {[clipboard_text: "x", on_copy: :a], [clipboard_text: "x"]},
    button: {[], [on_copy: :a]},
    button: {[size: "icon", icon: "trash"], [size: "icon"]},
    code_viewer: {[max_columns: 20_000], [max_columns: 20_001]},
    code_viewer: {[tab_width: 1], [tab_width: 0]},
    code_viewer: {[tab_width: 16], [tab_width: 17]},
    code_viewer: {[total_count: 5, on_range: :a], [total_count: 5]},
    dialog: {[width: 4096], [width: 4097]},
    dialog: {[width: 1], [width: 0]},
    dialog: {[trigger: true, on_change: :a], [trigger: true]},
    dropdown_menu: {[on_change: :a, item: [disabled: true]], [on_change: :a, on_select: nil]},
    input:
      {[multiline: true, on_submit: :a, max_lines: 64],
       [multiline: true, on_submit: :a, max_lines: 65]},
    input:
      {[multiline: true, on_submit: :a, min_lines: 4],
       [multiline: true, on_submit: :a, min_lines: 5]},
    input: {[multiline: true, submit_policy: "newline"], [multiline: true]},
    input: {[on_submit: :a], [multiline: true, submit_policy: "newline", on_submit: :a]},
    pan_zoom: {[fit_padding: 0], [fit_padding: -1]},
    pan_zoom: {[scale: 10], [scale: 10.1]},
    progress: {[value: 100], [value: 101]},
    progress: {[value: 0], [value: -1]},
    radio_group: {[value: "x"], [value: "y"]},
    select: {[value: nil], [value: "y"]},
    slider: {[value: 100, step: 0.1], [value: 101]},
    slider: {[], [step: 0]},
    split: {[sizes: [100, 100]], [sizes: [99, 100]]},
    split: {[max_sizes: [100_000, 100_000]], [max_sizes: [100_001, 100_000]]},
    table_column: {[width: 24], [width: 23]},
    table_column: {[width: 2000], [width: 2001]},
    tabs: {[value: "x"], [value: "y"]},
    tabs:
      {[options: [%{label: "X", value: "x", icon: "list"}]],
       [options: [%{label: "X", value: "x", icon: "no such"}]]},
    tooltip: {[delay: 60_000], [delay: 60_001]},
    tooltip: {[delay: 0], [delay: -1]},
    tree: {[total_count: 5, on_range: :a], [total_count: 5]},
    tree: {[offset: 1, total_count: 2, on_range: :a], [offset: 1, total_count: 2]},
    tree_item: {[level: 2, parent_id: "x"], [level: 2]},
    tree_item: {[branch: true, expanded: true], [expanded: true]},
    tree_item: {[position: 2, set_size: 2], [position: 3, set_size: 2]},
    tree_item: {[], [position: 1]},
    tree_item: {[], [set_size: 1]},
    virtual_collection: {[overdraw: 4096], [overdraw: 4097]},
    virtual_collection: {[overdraw: 0], [overdraw: -1]},
    virtual_list: {[total_count: 5, on_range: :a], [total_count: 5]},
    virtual_list:
      {[on_range: :a, selected: "row", selected_index: 0], [on_range: :a, selected: "row"]},
    virtual_list: {[selected: "row"], [selected: "row", selected_index: 0]},
    data_table: {[total_count: 5, on_range: :a], [total_count: 5]},
    data_table: {[sortable: true, on_sort: :a], [sortable: true]},
    data_table: {[], [cells: 2]}
  ]

  test "what the page says of a value is where the control draws the line" do
    draw = drawn()

    for {name, {drawn, refused}} <- @edges do
      needed = Map.new(needed(name), &{&1, value(to_string(&1))})

      assert {name, drawn, draw[name].(Map.merge(needed, Map.new(drawn)))} ==
               {name, drawn, :drawn}

      if refused != [],
        do:
          assert(
            draw[name].(Map.merge(needed, Map.new(refused))) != :drawn,
            inspect({name, refused})
          )
    end
  end

  test "without `total_count` a list has as many rows as stand between its tags" do
    rows = for id <- ["a", "b", "c"], do: UI.virtual_list_item(%{id: id})
    assert Map.new(UI.virtual_list(%{id: "l", label: "L", children: rows}).attrs).total_count == 3
  end

  defp needed(:dropdown_menu), do: [:id, :label, :on_change, :on_select]
  defp needed(:popover), do: [:id, :label, :on_change]
  defp needed(:drop_target), do: [:id, :on_drop]

  defp needed(name) do
    control = UI.__controls__()[name] || Overlay.__controls__()[name]
    for needed <- control.required, do: Tag.attribute(needed) || needed
  end

  # Up to its slots, which have tables of their own.
  defp own(sections, name) do
    (sections["`<.#{name}>`"] || sections["`<Overlay.#{name}>`"])
    |> String.split("\nSlot `")
    |> hd()
  end

  defp value("on_" <> event), do: {String.to_atom(event), 1}
  defp value("options"), do: ["x"]
  defp value("runs"), do: []
  defp value("sizes"), do: [200, 200]
  defp value("content_" <> _side), do: 10
  defp value(_text), do: "x"

  # Every control, with what stands between its tags, in what it can stand in.
  defp drawn do
    text = %Element{type: :text, attrs: [], children: ["x"]}
    slot = &%Slot{attrs: &1, children: ["x"]}

    inside = %{
      data_table: &table/1,
      dialog: &Map.put(&1, :content, [slot.([])]),
      dropdown_menu:
        &Map.merge(
          %{trigger: [slot.([])]},
          Map.put(&1, :item, [slot.([value: "v"] ++ (&1[:item] || []))])
        ),
      field: &Map.put(&1, :children, [text]),
      pan_zoom: &Map.put(&1, :children, [text]),
      popover: &Map.merge(&1, %{trigger: [slot.([])], content: [slot.([])]}),
      split: &Map.put(&1, :children, [text, text]),
      tooltip: &Map.merge(&1, %{trigger: [slot.([])], content: [slot.([])]}),
      virtual_list: &Map.put(&1, :children, [UI.virtual_list_item(%{id: "row"})])
    }

    for module <- [UI, Overlay], {name, _control} <- module.__controls__(), into: %{} do
      {name,
       fn attributes ->
         attributes =
           if attributes[:trigger] == true,
             do: %{attributes | trigger: [slot.([])]},
             else: attributes

         attributes = Map.get(inside, name, & &1).(attributes)

         try do
           module |> apply(name, [attributes]) |> in_its_place(name) |> Hob.Window.Tree.encode()
           :drawn
         rescue
           error in [ArgumentError, KeyError, Hob.Element.RefusedError] ->
             Exception.message(error)
         end
       end}
    end
  end

  # A tree looks at its items, and a table at its columns.
  defp in_its_place(item, :tree_item),
    do: UI.tree(%{id: "tree", label: "T", on_change: :a, on_toggle: :a, children: [item]})

  defp in_its_place(column, :table_column),
    do: UI.data_table(%{id: "t", label: "T", children: [column]})

  defp in_its_place(control, _name), do: control

  defp table(attributes) do
    {own, attributes} = Map.split(attributes, [:sortable, :cells])

    cells =
      for _cell <- 1..(own[:cells] || 1), do: %Element{type: :text, attrs: [], children: ["x"]}

    column = UI.table_column(%{id: "c", label: "C", sortable: own[:sortable] || false})
    Map.put(attributes, :children, [column, UI.table_row(%{id: "r", children: cells})])
  end

  test "it says what is needed, what a value may be, and how an event arrives", %{
    sections: sections
  } do
    button = sections["`<.button>`"]
    assert button =~ ~r/\| \*\*`label`\*\* \| text \| needed \|/
    assert button =~ ~r/\| `variant` \| .*`"danger"`.* \| `"default"` \|/
    assert button =~ "| `disabled` | `true` or `false` | `false` |"
    assert button =~ "`{:click, tag, info}`"
    assert button =~ "Text between its tags is its `label`"

    assert sections["`<.input>`"] =~
             ~r/\*\*`on_change`\*\* \| a tag; arrives as `{:change, tag, value}`/

    assert sections["`<.slider>`"] =~ "| `max` | a number | `100.0` |"
    assert sections["`<.icon>`"] =~ "needed, or `file`"
    assert sections["`<Overlay.dropdown_menu>`"] =~ "Slot `<:item>`, needed, as many as you like:"
  end
end

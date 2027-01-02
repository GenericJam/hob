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

  # What stands in the generator by hand, by attribute, or `:all` for a remark: what is drawn, and beside it what
  # isn't.
  @range [on_range: :a, total_count: 9]
  @lists for list <- [:virtual_list, :data_table, :tree, :code_viewer],
             {about, edge} <- [
               on_range: {[total_count: 5, on_range: :a], [total_count: 5]},
               on_range: {[offset: 1, total_count: 2, on_range: :a], [offset: 1, total_count: 2]},
               total_count: {[total_count: 1], [total_count: 0]},
               selected: {[selected: "row"], [selected: "hidden"]},
               reveal: {[reveal: "row"], [reveal: "hidden"]},
               all: {@range ++ [selected: "far", selected_index: 8], @range ++ [selected: "far"]},
               all: {@range ++ [reveal: "far", reveal_index: 8], @range ++ [reveal: "far"]},
               all: {@range, @range ++ [selected_index: 8]},
               all: {@range, @range ++ [selected: "far", selected_index: 9]},
               all: {[selected: "row"], [selected: "row", selected_index: 0]},
               all: {[offset: 1, total_count: 2, on_range: :a], [offset: 1, on_range: :a]}
             ],
             do: {list, about, edge}
  @edges @lists ++
           [
             {:accordion, :expanded, {[expanded: ["one"]], [expanded: ["none"]]}},
             {:accordion, :expanded,
              {[expanded: ["one", "two"], multiple: true], [expanded: ["one", "two"]]}},
             {:button, :all, {[size: "icon", icon: "trash"], [size: "icon"]}},
             {:button, :clipboard_text,
              {[clipboard_text: String.duplicate("x", 1_048_576), on_copy: :a],
               [clipboard_text: String.duplicate("x", 1_048_577), on_copy: :a]}},
             {:button, :file_max_bytes, {[file_max_bytes: 1], [file_max_bytes: 0]}},
             {:button, :file_max_bytes,
              {[file_max_bytes: 26_214_400], [file_max_bytes: 26_214_401]}},
             {:button, :icon, {[size: "icon", icon: "trash"], [size: "icon"]}},
             {:button, :on_copy, {[clipboard_text: "x", on_copy: :a], [clipboard_text: "x"]}},
             {:button, :on_copy, {[], [on_copy: :a]}},
             {:code_viewer, :all, {[], [children: :other]}},
             {:code_viewer, :max_columns, {[max_columns: 20_000], [max_columns: 20_001]}},
             {:code_viewer, :max_columns, {[max_columns: 0], [max_columns: -1]}},
             {:code_viewer, :tab_width, {[tab_width: 1], [tab_width: 0]}},
             {:code_viewer, :tab_width, {[tab_width: 16], [tab_width: 17]}},
             {:data_table, :all, {[], [cells: 2]}},
             {:data_table, :all, {[], [children: :rows_first]}},
             {:data_table, :all, {[columns: 64], [columns: 65]}},
             {:data_table, :all, {[columns: 1], [children: :no_columns]}},
             {:data_table, :on_sort, {[sortable: true, on_sort: :a], [sortable: true]}},
             {:data_table, :selected_column,
              {[selected_column: "c1"], [selected_column: "none"]}},
             {:data_table, :sort_column,
              {[sortable: true, on_sort: :a, sort_column: "c1", sort_direction: "ascending"],
               [sort_column: "c1", sort_direction: "ascending"]}},
             {:data_table, :sort_column,
              {[], [sortable: true, on_sort: :a, sort_direction: "ascending"]}},
             {:data_table, :sort_direction,
              {[], [sortable: true, on_sort: :a, sort_column: "c1"]}},
             {:dialog, :on_change, {[trigger: true, on_change: :a], [trigger: true]}},
             {:dialog, :width, {[width: 4096], [width: 4097]}},
             {:dialog, :width, {[width: 1], [width: 0]}},
             {:drop_target, :on_drop, {[], [on_drop: nil]}},
             {:dropdown_menu, :all, {[], [item_text: ""]}},
             {:dropdown_menu, :all, {[], [items: 2]}},
             {:dropdown_menu, :on_change, {[], [on_change: nil]}},
             {:dropdown_menu, :on_select,
              {[on_select: nil, item: [disabled: true]], [on_select: nil]}},
             {:field, :all, {[], [children: :two]}},
             {:field, :all, {[], [children: :none]}},
             {:field, :error, {[error: nil], [error: ""]}},
             {:field, :help, {[help: nil], [help: ""]}},
             {:input, :all,
              {[multiline: true, on_submit: :a], [multiline: true, on_submit: :a, masked: true]}},
             {:input, :all,
              {[multiline: true, newlines: false],
               [multiline: true, newlines: false, submit_policy: "newline"]}},
             {:input, :all,
              {[on_submit: :a], [multiline: true, submit_policy: "newline", on_submit: :a]}},
             {:input, :max_lines,
              {[multiline: true, on_submit: :a, max_lines: 64],
               [multiline: true, on_submit: :a, max_lines: 65]}},
             {:input, :min_lines,
              {[multiline: true, on_submit: :a, min_lines: 4],
               [multiline: true, on_submit: :a, min_lines: 5]}},
             {:input, :min_lines,
              {[multiline: true, on_submit: :a, min_lines: 1],
               [multiline: true, on_submit: :a, min_lines: 0]}},
             {:input, :on_submit,
              {[multiline: true, submit_policy: "newline"], [multiline: true]}},
             {:input, :on_submit, {[multiline: true, newlines: false], [multiline: true]}},
             {:pan_zoom, :all, {[], [children: :two]}},
             {:pan_zoom, :all, {[], [children: :none]}},
             {:pan_zoom, :fit_padding, {[fit_padding: 0], [fit_padding: -1]}},
             {:pan_zoom, :scale, {[scale: 10], [scale: 10.1]}},
             {:pan_zoom, :scale, {[scale: 0.25], [scale: 0.2]}},
             {:popover, :on_change, {[], [on_change: nil]}},
             {:progress, :value, {[value: 100], [value: 101]}},
             {:progress, :value, {[value: 0], [value: -1]}},
             {:radio_group, :value, {[value: "x"], [value: "y"]}},
             {:rich_text, :on_link, {[runs: :link, on_link: :a], [runs: :link]}},
             {:select, :value, {[value: nil], [value: "y"]}},
             {:slider, :all, {[scale: "logarithmic", min: 1, value: 1], [scale: "logarithmic"]}},
             {:slider, :all, {[min: 10, value: 10], [min: 10]}},
             {:slider, :all, {[min: -10, max: -1, value: -5], [min: -10, max: -1]}},
             {:slider, :max, {[max: 1], [max: 0]}},
             {:slider, :step, {[step: 0.1], [step: 0]}},
             {:slider, :value, {[value: 100], [value: 101]}},
             {:slider, :value, {[value: 0], [value: -1]}},
             {:split, :all, {[], [children: :three]}},
             {:split, :all, {[], [children: :one]}},
             {:split, :max_sizes,
              {[max_sizes: [100_000, 100_000]], [max_sizes: [100_001, 100_000]]}},
             {:split, :min_sizes, {[min_sizes: [0, 0]], [min_sizes: [-1, 0]]}},
             {:split, :sizes, {[sizes: [100, 100]], [sizes: [99, 100]]}},
             {:split, :sizes, {[max_sizes: [200, 200]], [max_sizes: [199, 200]]}},
             {:table_column, :width, {[width: 24], [width: 23]}},
             {:table_column, :width, {[width: 2000], [width: 2001]}},
             {:tabs, :all,
              {[options: [%{label: "X", value: "x", icon: "list"}]],
               [options: [%{label: "X", value: "x", icon: "no such"}]]}},
             {:tabs, :value, {[value: "x"], [value: "y"]}},
             {:tooltip, :all, {[], [content: :element]}},
             {:tooltip, :delay, {[delay: 60_000], [delay: 60_001]}},
             {:tooltip, :delay, {[delay: 0], [delay: -1]}},
             {:tree, :all, {[], [children: :other]}},
             {:tree_item, :expanded, {[branch: true, expanded: true], [expanded: true]}},
             {:tree_item, :parent_id, {[level: 2, parent_id: "x"], [level: 2]}},
             {:tree_item, :position, {[position: 2, set_size: 2], [position: 3, set_size: 2]}},
             {:tree_item, :position, {[], [set_size: 1]}},
             {:tree_item, :set_size, {[], [position: 1]}},
             {:virtual_collection, :overdraw, {[overdraw: 4096], [overdraw: 4097]}},
             {:virtual_collection, :overdraw, {[overdraw: 0], [overdraw: -1]}},
             {:virtual_collection, :reveal, {[reveal: "row"], [reveal: "none"]}}
           ]

  # Only the native side knows these: what there is without the attribute, and what a change brings.
  @native [
    button: :size,
    button: :variant,
    accordion: :on_change,
    pan_zoom: :on_change,
    radio_group: :orientation,
    select: :menu_width,
    split: :on_change,
    tabs: :size,
    tabs: :variant
  ]

  test "what the page says of a value is where the control draws the line" do
    draw = drawn()

    for {name, _about, {drawn, refused}} <- @edges do
      needed = Map.new(needed(name), &{&1, value(to_string(&1))})

      assert {name, drawn, draw[name].(Map.merge(needed, Map.new(drawn)))} ==
               {name, drawn, :drawn}

      assert draw[name].(Map.merge(needed, Map.new(refused))) != :drawn, inspect({name, refused})
    end
  end

  test "nothing stands in the generator by hand without such an edge" do
    edges =
      for {name, about, _edge} <- @edges, do: if(about == :all, do: name, else: {name, about})

    assert ControlsPage.by_hand() -- (edges ++ @native) == []
    assert Enum.uniq(edges ++ @native) -- ControlsPage.by_hand() == []
  end

  test "ids and options are as the page says" do
    assert Hob.Window.Tree.encode(UI.input(%{id: 3, label: "L", on_change: :a})) ==
             Hob.Window.Tree.encode(UI.input(%{id: "3", label: "L", on_change: :a}))

    option = %{label: "X", value: "x", disabled: true}

    for {name, kept?} <- [select: true, radio_group: true, tabs: false, combobox: false] do
      draw =
        &Map.new(
          apply(UI, name, [%{id: "i", label: "L", value: "x", options: &1, on_change: :a}]).attrs
        )

      draw = if name == :tabs, do: fn options -> draw_tabs(options) end, else: draw
      assert [drawn] = draw.([option]).options
      assert {name, drawn[:disabled] == true} == {name, kept?}
      assert_raise ArgumentError, fn -> draw.([option, {"All", ""}]) end
      assert_raise ArgumentError, fn -> draw.([option, {"Other", "x"}]) end
    end
  end

  defp draw_tabs(options),
    do: Map.new(UI.tabs(%{id: "i", value: "x", options: options, on_change: :a}).attrs)

  test "a label or a title that is needed can't be empty, and another text can" do
    for {name, draw} <- drawn(), name != :icon, text <- [:label, :title], text in needed(name) do
      needed = Map.new(needed(name), &{&1, value(to_string(&1))})
      assert draw.(Map.put(needed, text, "")) != :drawn, "#{name} draws with an empty #{text}"
    end

    assert %Element{} = UI.code_line(%{id: "l", text: ""})
    assert %Element{} = UI.rich_text(%{id: "r", label: "R", text: "", runs: []})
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
    for module <- [UI, Overlay], {name, _control} <- module.__controls__(), into: %{} do
      {name,
       fn attributes ->
         attributes =
           for {attribute, value} <- attributes,
               value != nil or attribute in [:value, :help, :error],
               into: %{},
               do: {attribute, value}

         try do
           module
           |> apply(name, [inside(name, attributes)])
           |> in_its_place(name)
           |> Hob.Window.Tree.encode()

           :drawn
         rescue
           error in [ArgumentError, KeyError, Hob.Element.RefusedError] ->
             Exception.message(error)
         end
       end}
    end
  end

  @row %{id: "row"}

  defp inside(name, %{children: others} = attributes) when is_atom(others),
    do: %{attributes | children: others(name, others)}

  defp inside(:accordion, attributes) do
    items = for id <- ["one", "two"], do: UI.accordion_item(%{id: id, title: id})
    Map.put(attributes, :children, items)
  end

  defp inside(:code_viewer, attributes),
    do: Map.put(attributes, :children, [UI.code_line(%{id: "row", text: "x"})])

  defp inside(:data_table, attributes) do
    {own, attributes} = Map.split(attributes, [:sortable, :cells, :columns])
    columns = own[:columns] || 1
    row = UI.table_row(%{id: "row", children: texts(own[:cells] || columns)})
    Map.put(attributes, :children, columns(columns, own[:sortable] || false) ++ [row])
  end

  defp inside(:dialog, attributes) do
    trigger = if attributes[:trigger], do: %{trigger: [slot()]}, else: %{}
    attributes |> Map.merge(trigger) |> Map.put(:content, [slot()])
  end

  defp inside(:dropdown_menu, attributes) do
    {own, attributes} = Map.split(attributes, [:item, :items, :item_text])
    item = %Slot{attrs: [value: "v"] ++ (own[:item] || []), children: [own[:item_text] || "x"]}
    Map.merge(attributes, %{trigger: [slot()], item: List.duplicate(item, own[:items] || 1)})
  end

  defp inside(:field, attributes), do: Map.put(attributes, :children, texts(1))
  defp inside(:pan_zoom, attributes), do: Map.put(attributes, :children, texts(1))

  defp inside(:popover, attributes),
    do: Map.merge(attributes, %{trigger: [slot()], content: [slot()]})

  defp inside(:rich_text, %{runs: :link} = attributes) do
    range = Hob.Text.Range.new(Hob.Text.Position.new(0, 0), Hob.Text.Position.new(0, 1))
    %{attributes | runs: [Hob.Text.RichRun.new(range, link: "https://example.com")]}
  end

  defp inside(:split, attributes), do: Map.put(attributes, :children, texts(2))

  defp inside(:tooltip, %{content: :element} = attributes),
    do: %{
      inside(:tooltip, Map.delete(attributes, :content))
      | content: [%Slot{children: [UI.progress(%{id: "p", label: "P"})]}]
    }

  defp inside(:tooltip, attributes),
    do: Map.merge(attributes, %{trigger: [slot()], content: [slot()]})

  defp inside(:tree, attributes), do: Map.put(attributes, :children, [UI.tree_item(@row)])

  defp inside(:virtual_list, attributes),
    do: Map.put(attributes, :children, [UI.virtual_list_item(@row)])

  defp inside(:virtual_collection, attributes),
    do: Map.put(attributes, :children, [UI.virtual_item(@row)])

  defp inside(_name, attributes), do: attributes

  defp others(:data_table, :rows_first),
    do: [UI.table_row(%{id: "row", children: texts(1)}) | columns(1, false)]

  defp others(:data_table, :no_columns), do: [UI.table_row(%{id: "row", children: []})]
  defp others(_name, :other), do: [UI.virtual_list_item(@row)]
  defp others(_name, :none), do: []
  defp others(_name, :one), do: texts(1)
  defp others(_name, :two), do: texts(2)
  defp others(_name, :three), do: texts(3)

  defp slot, do: %Slot{children: ["x"]}

  defp texts(number),
    do: List.duplicate(%Element{type: :text, attrs: [], children: ["x"]}, number)

  defp columns(number, sortable?),
    do: for(n <- 1..number, do: UI.table_column(%{id: "c#{n}", label: "C", sortable: sortable?}))

  # A tree looks at its items, and a table at its columns.
  defp in_its_place(item, :tree_item),
    do: UI.tree(%{id: "tree", label: "T", on_change: :a, on_toggle: :a, children: [item]})

  defp in_its_place(column, :table_column),
    do: UI.data_table(%{id: "t", label: "T", children: [column]})

  defp in_its_place(control, _name), do: control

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

    assert sections["`<.slider>`"] =~ "| `min` | a number | `0.0` |"
    assert sections["`<.icon>`"] =~ "needed, or `file`"
    assert sections["`<Overlay.dropdown_menu>`"] =~ "Slot `<:item>`, needed, as many as you like:"
  end
end

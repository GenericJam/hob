defmodule Hob.Maintainer.ControlsPage do
  @moduledoc """
  Makes the guide "All controls" from what the compiler checks a template against
  (`c:Hob.Template.Control.__controls__/0`), and from the schema, which knows the values.

  An agent has the sources of its dependencies and no HexDocs. Without the page it reads the schema for the
  name of an attribute.

  The schema has names and kinds. What a control refuses beyond that, when it is drawn, stands here by hand
  (`@more`, `@remarks`), and `controls_page_test.exs` has an edge for each: what is drawn, and what isn't.
  """

  alias Hob.Event.Tag
  alias Hob.Template.Control

  @path "apps/hob/guides/ui/all-controls.md"

  # These are put together from elements, so the schema has no types for them.
  @by_hand %{
    field: %{label: :string, help: :string, error: :string, required: :boolean},
    icon: %{id: :id, name: :icon, file: :icon_file, label: :string}
  }

  @rows "the number of rows between its tags"
  @row "the id of a row"
  @on_range "needed if `total_count` isn't the number of rows, or `offset` isn't 0"
  @one_of_options "the value of one of its options"
  @split_sizes "a list of two numbers from 0 to 100000"

  # By control and attribute: what it takes, what is there without it, or both.
  @more %{
    accordion: %{
      expanded: [takes: "a list of ids of its items, one at most without `multiple`"],
      on_change: [value: "the ids that are open, a list"]
    },
    button: %{
      clipboard_text: [takes: "text of 1 MiB at most; `on_copy` copies it"],
      file_max_bytes: [takes: "a whole number from 1 to 26214400"],
      icon: [without: "needed with `size=\"icon\"`"],
      on_copy: [without: "needed with `clipboard_text`, and only with it"],
      size: [without: "`\"md\"`"],
      variant: [without: "`\"default\"`"]
    },
    code_viewer: %{
      max_columns: [takes: "a whole number from 0 to 20000"],
      on_range: [without: @on_range],
      reveal: [takes: "the id of a line"],
      selected: [takes: "the id of a line"],
      tab_width: [takes: "a whole number from 1 to 16"],
      total_count: [without: @rows]
    },
    data_table: %{
      on_range: [without: @on_range],
      on_sort: [without: "needed with a `sortable` column"],
      reveal: [takes: @row],
      selected: [takes: @row],
      selected_column: [takes: "the id of a column"],
      sort_column: [
        takes: "the id of a `sortable` column",
        without: "needed with `sort_direction`"
      ],
      sort_direction: [without: "`\"none\"`; another is needed with `sort_column`"],
      total_count: [without: @rows]
    },
    dialog: %{
      on_change: [without: "needed with a `<:trigger>`"],
      width: [takes: "a number above 0, 4096 at most"]
    },
    drop_target: %{on_drop: [without: :needed]},
    dropdown_menu: %{
      on_change: [without: :needed],
      on_select: [without: "needed, unless each item is disabled"]
    },
    field: %{
      error: [takes: "text that isn't empty, or `nil`"],
      help: [takes: "text that isn't empty, or `nil`"]
    },
    input: %{
      max_lines: [takes: "a whole number from `min_lines` to 64"],
      min_lines: [takes: "a whole number from 1 to `max_lines`"],
      on_submit: [
        without:
          "needed with `multiline`, unless `newlines={false}` or `submit_policy=\"newline\"`"
      ]
    },
    pan_zoom: %{
      fit_padding: [takes: "a number, 0 or more"],
      on_change: [value: "`[pan_x, pan_y, scale, zoom]`"],
      scale: [takes: "a number from `min_scale` to `max_scale`"]
    },
    popover: %{on_change: [without: :needed]},
    progress: %{value: [takes: "a number from 0 to `max`"]},
    radio_group: %{
      orientation: [without: "`\"vertical\"`"],
      value: [takes: @one_of_options]
    },
    rich_text: %{on_link: [without: "needed if a run has a `link`"]},
    select: %{
      menu_width: [without: "the width of the select"],
      value: [takes: @one_of_options <> ", or `nil`"]
    },
    slider: %{
      max: [takes: "a number above `min`"],
      step: [takes: "a number above 0"],
      value: [takes: "a number from `min` to `max`"]
    },
    split: %{
      max_sizes: [takes: @split_sizes],
      min_sizes: [takes: @split_sizes],
      on_change: [value: "the two sizes, `[first, second]`"],
      sizes: [takes: @split_sizes <> ", each within `min_sizes` and `max_sizes`"]
    },
    table_column: %{width: [takes: "a number from 24 to 2000"]},
    tabs: %{
      size: [without: "`\"md\"`"],
      value: [takes: @one_of_options],
      variant: [without: "`\"tab\"`"]
    },
    tooltip: %{delay: [takes: "milliseconds, from 0 to 60000"]},
    tree: %{
      on_range: [without: @on_range],
      reveal: [takes: @row],
      selected: [takes: @row],
      total_count: [without: @rows]
    },
    tree_item: %{
      expanded: [takes: "`true` or `false`, and `true` only with `branch`"],
      parent_id: [takes: "the id of the row it is in", without: "needed with a `level` above 1"],
      position: [takes: "a whole number from 1 to `set_size`", without: "needed with `set_size`"],
      set_size: [without: "needed with `position`"]
    },
    virtual_collection: %{
      overdraw: [takes: "a number from 0 to 4096"],
      reveal: [takes: "the id of an item"]
    },
    virtual_list: %{
      on_range: [without: @on_range],
      reveal: [takes: @row],
      selected: [takes: @row],
      total_count: [without: @rows]
    }
  }

  @with_range "Without `on_range`, `selected` and `reveal` are ids of rows that are there: take them away with the " <>
                "row, as when a filter hides it. With `on_range` they may be of any row, and each goes with its " <>
                "index, `selected_index` and `reveal_index`, counted from 0 among all rows. `total_count` is " <>
                "the number of all rows, so never less than `offset` and the rows that are there."

  @remarks %{
    button: "`size=\"icon\"` shows the icon alone, and the label as a tooltip.",
    code_viewer: "Only `<.code_line>`s stand between its tags. " <> @with_range,
    data_table:
      "First its `<.table_column>`s, 1 to 64 of them, then its `<.table_row>`s, with an element for each " <>
        "column. " <> @with_range,
    dropdown_menu:
      "The text between the tags of an `<:item>` is its label, and needed. No two items have the same `value`.",
    field: "Exactly one element stands between its tags.",
    input:
      "`multiline` goes with neither `masked` nor, if `newlines={false}`, `submit_policy=\"newline\"`. With both " <>
        "`multiline` and `submit_policy=\"newline\"` it takes no `on_submit`, as Enter makes a new line.",
    pan_zoom: "Exactly one element stands between its tags.",
    slider:
      "`scale=\"logarithmic\"` needs a `min` above 0. Give a `value` if 0 isn't between `min` and `max`.",
    split: "Exactly two elements stand between its tags.",
    tabs: "An option takes an icon too: `%{label: \"List\", value: \"list\", icon: \"list\"}`.",
    tooltip: "Its `<:content>` is text only.",
    tree: "Only `<.tree_item>`s stand between its tags. " <> @with_range,
    virtual_list: @with_range
  }

  @doc "What stands here by hand: `{control, attribute}`, or the control alone for a remark."
  @spec by_hand() :: [atom() | {atom(), atom()}]
  def by_hand do
    for({control, more} <- @more, {attribute, _said} <- more, do: {control, attribute}) ++
      Map.keys(@remarks)
  end

  @doc "Where the page is, from the root of the repository."
  @spec path() :: Path.t()
  def path, do: @path

  @doc "The page as it has to be."
  @spec generate() :: String.t()
  def generate do
    components =
      Map.new(
        Hob.Schema.Surfaces.components() ++ Hob.Components.Schema.components(),
        fn component ->
          {Atom.to_string(component.tag), component}
        end
      )

    for({module, heading, written} <- modules(), do: part(module, heading, written, components))
    |> then(&[intro() | &1])
    |> IO.iodata_to_binary()
  end

  defp modules do
    [
      {Hob.UI, "Hob.UI", "`import Hob.UI` lets you write `<.button>`."},
      {Hob.UI.Overlay, "Hob.UI.Overlay",
       "`alias Hob.UI.Overlay` lets you write `<Overlay.dialog>`. They have slots, which stand between " <>
         "their tags."}
    ]
  end

  defp intro do
    """
    # All controls

    <!-- Made by `mix hob.controls` from what the compiler knows. Don't edit it. -->

    Every control as a `Hob.Window` takes it: each attribute, the values, and how its events arrive. The
    compiler refuses a name that isn't here. What the controls are for is in the guides that
    [UI components](components.md) lists.

    - What is **needed** is in bold. Every control takes `class` and `style` too. Where the last column is
      empty, there is nothing without it, or hob's own look.
    - An **event** is written as `on_change={tag}`, and arrives in `handle_info/2` as it stands beside it. `tag`
      is any term of yours. [Events of a window](events.md) says what `value` and `info` are, where it isn't
      said here.
    - An **id** is text or a whole number, which comes back in an event as its text, `"3"`. It is unique in
      the window, those of columns and rows included: two tables can't both have a column `"name"`.
    - A **label** or a **title** that is needed can't be empty.
    - A list of **options** has `"Small"`, `{"Small", "s"}` or `%{label: "Small", value: "s"}`. In a select and
      a radio group the map takes `disabled: true` as well. Tabs and a combobox ignore that. A label and a value
      are texts and never empty, so "All" is `{"All", "all"}`, and no two options have the same value.
    """
  end

  defp part(module, heading, written, components) do
    summaries = summaries(module)
    tag = if module == Hob.UI, do: ".", else: "Overlay."

    controls =
      for {name, control} <- Enum.sort(module.__controls__()) do
        types = @by_hand[name] || types(components["ui_#{name}"])
        control(tag, name, control, types, Map.fetch!(summaries, name), components)
      end

    ["\n## #{heading}\n\n", written, "\n" | controls]
  end

  defp control(tag, name, control, types, summary, components) do
    slots =
      for {slot, its} <- control.slots do
        types = types(components["ui_#{name}_#{slot}"])
        ["\n", slot(slot, its, slot in control.required_slots), table(its, types, %{})]
      end

    # A remark says itself what stands between the tags, if anything does.
    said =
      if slots == [] and (control.inside == :none or @remarks[name] == nil),
        do: inside(control),
        else: ""

    remark = if remark = @remarks[name], do: " " <> remark, else: ""

    label = if control.label_between_tags, do: " Text between its tags is its `label`.", else: ""

    [
      "\n### `<#{tag}#{name}>`\n\n",
      summary,
      label,
      said,
      remark,
      "\n",
      table(control, types, @more[name] || %{})
      | slots
    ]
  end

  defp inside(%Control{label_between_tags: true}), do: ""
  defp inside(%Control{inside: :optional}), do: " Shows what stands between its tags."
  defp inside(%Control{inside: :none}), do: " Nothing stands between its tags."

  defp slot(name, control, needed?) do
    often =
      case {needed?, control.once} do
        {true, true} -> "needed, once"
        {false, true} -> "once at most"
        {true, false} -> "needed, as many as you like"
        {false, false} -> "as many as you like"
      end

    "Slot `<:#{name}>`, #{often}:\n"
  end

  defp table(control, types, more) do
    types = Map.merge(types, Map.new(control.icons, &{&1, :icon}))

    rows =
      for name <- control.attributes do
        name = Tag.attribute(name) || name
        row(name, needed(name, control.required), types[name], more[name] || [])
      end

    ["\n| Attribute | Takes | Without it |\n| --- | --- | --- |\n" | rows]
  end

  defp needed(name, required) do
    Enum.find_value(required, fn needed ->
      either = for one <- List.wrap(needed), do: Tag.attribute(one) || one
      if name in either, do: List.delete(either, name)
    end)
  end

  # `others` are those that would do in its place, or `nil` if it isn't needed.
  defp row(name, others, type, more) do
    takes = more[:takes] || if(type, do: takes(type), else: event(name, more[:value]))
    others = if more[:without] == :needed, do: [], else: others
    shown = if others, do: "**`#{name}`**", else: "`#{name}`"
    without = if others, do: needed(others), else: more[:without] || without(default(type))
    "| #{shown} | #{takes} | #{without} |\n"
  end

  defp needed([]), do: "needed"
  defp needed(others), do: "needed, or #{Enum.map_join(others, ", ", &"`#{&1}`")}"

  defp event(on, value) do
    "on_" <> kind = Atom.to_string(on)
    brings = if Tag.info?(String.to_existing_atom(kind)), do: "info", else: "value"
    said = if value, do: "; `value` is #{value}", else: ""
    "a tag; arrives as `{:#{kind}, tag, #{brings}}`#{said}"
  end

  # A slot without attributes of its own isn't in the schema. Every slot takes an `id`.
  defp types(nil), do: %{id: :id}
  defp types(component), do: component.attrs |> Map.new() |> Map.put(:id, :id)

  defp without(:none), do: ""
  defp without({:is, value}), do: "`#{inspect(value)}`"

  defp default({:default, _type, value}), do: {:is, value}
  defp default(:boolean), do: {:is, false}
  defp default(_type), do: :none

  # A type that isn't here stops the task, so that it gets its words.
  defp takes({:default, type}), do: takes(type)
  defp takes({:default, type, _value}), do: takes(type)
  defp takes({:enum, values}), do: Enum.map_join(values, ", ", &"`#{inspect(&1)}`")
  defp takes({:enum_list, values}), do: "a list of #{takes({:enum, values})}"
  defp takes(:id), do: "an id"
  defp takes(type) when type in [:string, :required_string], do: "text"
  defp takes(:accessibility_label), do: "text for screen readers, in place of the label"
  defp takes(:boolean), do: "`true` or `false`"
  defp takes(:number), do: "a number"
  defp takes(:non_negative_number), do: "a number, 0 or more"
  defp takes(:positive_number), do: "a number above 0"
  defp takes(:unit_number), do: "a number from 0 to 1"
  defp takes(:edge_fade_size), do: "a number from 1 to 256"
  defp takes(:positive_integer), do: "a whole number above 0"
  defp takes(:non_negative_integer), do: "a whole number, 0 or more"
  defp takes(:number_pair), do: "a list of two numbers"
  defp takes(:string_list), do: "a list of texts"
  defp takes(type) when type in [:select_options, :radio_options], do: "a list of options"
  defp takes(:rich_text_runs), do: "a list of `Hob.Text.RichRun`"

  defp takes(:paint_commands),
    do:
      "a list of rectangles and lines, 256 at most, as in [Presentation primitives](presentation-primitives.md)"

  defp takes(:icon), do: "the name of an icon of [Lucide's](icons.md)"
  defp takes(:icon_file), do: "the path of an SVG file of the app"

  # The first sentence of each function's documentation.
  defp summaries(module) do
    {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(module)

    for {{:function, name, 1}, _, _, %{"en" => text}, _} <- docs,
        into: %{},
        do: {name, first(text)}
  end

  defp first(text) do
    [sentence | _rest] = String.split(text, ~r/(?<=\.)\s|\n\n/, parts: 2)

    Regex.replace(~r/phx-[a-z-]+/, String.replace(sentence, "\n", " "), fn name ->
      name |> String.to_existing_atom() |> Tag.attribute() |> to_string()
    end)
  end
end

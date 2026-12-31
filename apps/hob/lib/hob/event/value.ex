defmodule Hob.Event.Value do
  @moduledoc """
  What an event of a `Hob.Window` brings: the third element of `{kind, tag, value}`.

  `Hob.Test` asks here before it sends one, so that a test can't send what no real window sends. The
  E2E tests ask the same of the events of a real window, so this can't drift from them.
  `t:Hob.Native.element_event/0` is the same in types.
  """

  alias Hob.Text

  # In the order a click has them.
  @modifiers [:primary, :ctrl, :alt, :shift]
  @overlays [:ui_dialog, :ui_popover, :ui_dropdown_menu]
  @rows %{
    ui_virtual_list: :ui_virtual_list_item,
    ui_data_table: :ui_table_row,
    ui_tree: :ui_tree_item,
    ui_code_viewer: :ui_code_line
  }

  @doc """
  The value as `element` sends it with an event of this kind, or what it sends instead.

  `element` is one of a tree of `Hob.Window.Written`. Of a click the modifiers are put in order, and
  a slider's number is a float.
  """
  @spec check(Hob.Event.Tag.kind(), map(), term()) :: {:ok, term()} | {:error, String.t()}
  def check(:click, _element, %{modifiers: held} = value) when map_size(value) == 1 do
    if is_list(held) and not List.improper?(held) and held -- @modifiers == [],
      do: {:ok, %{modifiers: Enum.filter(@modifiers, &(&1 in held))}},
      else: not_modifiers()
  end

  def check(:click, _element, _value), do: not_modifiers()

  def check(kind, element, value) do
    case expected(kind, element, value) do
      true -> {:ok, value}
      {:ok, value} -> {:ok, value}
      {true, _expected} -> {:ok, value}
      {false, expected} -> {:error, expected}
    end
  end

  @doc "What `:pointer` brings: where in an element of `{width, height}` the pointer is."
  @spec pointer(:down | :move | :up, {number(), number()}, {number(), number()}) :: map()
  def pointer(phase, {x, y}, {width, height}),
    do: %{phase: phase, x: x, y: y, width: width, height: height}

  defp not_modifiers,
    do: {:error, "%{modifiers: held}, with none or some of #{inspect(@modifiers)} in the list"}

  # ── Of a control ──────────────────────────────────────────────────────────

  defp expected(:change, %{type: type} = element, value) when type in [:ui_input, :text_input],
    do: {text?(value) and (lines?(element) or not (value =~ ~r/[\r\n]/)), "a text of one line"}

  defp expected(:change, %{type: type, attrs: attrs}, value)
       when type in [:ui_checkbox, :ui_switch],
       do: other_state(value, attrs[:checked] == true)

  defp expected(:change, %{type: type, attrs: attrs}, value) when type in @overlays,
    do: other_state(value, attrs[:open] == true)

  defp expected(:change, %{type: type, attrs: attrs}, value)
       when type in [:ui_select, :ui_combobox, :ui_radio_group, :ui_tabs] do
    offered = for option <- attrs[:options] || [], value = enabled_option(option), do: value
    offered = if attrs[:cleanable] == true, do: offered ++ [nil], else: offered
    one_of(value, offered)
  end

  defp expected(:change, %{type: :ui_accordion, attrs: attrs, children: items}, value) do
    ids = for %{attrs: %{id: id}} <- items, do: id
    most = if attrs[:multiple] == true, do: length(ids), else: 1

    {is_list(value) and value == Enum.filter(ids, &(&1 in value)) and length(value) <= most,
     "the IDs of the items that are open then, in order and at most #{most}, of #{inspect(ids)}"}
  end

  defp expected(kind, %{type: :ui_slider, attrs: attrs}, value)
       when kind in [:change, :release] do
    {least, most} = {attrs[:min] || 0, attrs[:max] || 100}

    if is_number(value) and value >= least and value <= most,
      do: {:ok, value / 1},
      else: {false, "a number from #{least} to #{most}"}
  end

  defp expected(:change, %{type: :ui_split}, value),
    do: {numbers?(value, 2), "the two sizes, as [first, second]"}

  defp expected(:change, %{type: :ui_pan_zoom}, value),
    do: {numbers?(value, 4), "[pan_x, pan_y, scale, zoom]"}

  defp expected(:select, %{type: :ui_dropdown_menu, children: items}, value) do
    offered =
      for %{type: :ui_dropdown_menu_item, attrs: attrs} <- items, attrs[:disabled] != true do
        attrs[:value]
      end

    one_of(value, offered)
  end

  defp expected(kind, element, value) when kind in [:submit, :search],
    do: {text?(value) and (kind == :search or lines?(element) or not (value =~ "\n")), "a text"}

  defp expected(:link, element, value), do: one_of(value, links(element.attrs[:runs]))

  # ── Of rows ───────────────────────────────────────────────────────────────

  defp expected(kind, %{type: type} = element, value)
       when is_map_key(@rows, type) and kind in [:change, :activate],
       do: one_of(value, rows(element))

  defp expected(:toggle, element, value) do
    branches =
      for %{attrs: %{id: id, branch: true} = attrs} <- element.children,
          attrs[:disabled] != true,
          do: id

    one_of(value, branches)
  end

  defp expected(:sort, element, value),
    do: one_of(value, columns(element, &(&1[:sortable] == true)))

  defp expected(:cell_change, element, value) do
    {rows, columns} = {rows(element), columns(element, fn _attrs -> true end)}

    {match?([row, column] when is_binary(row) and is_binary(column), value) and
       hd(value) in rows and List.last(value) in columns,
     "[row_id, column_id], of the rows #{inspect(rows)} and the columns #{inspect(columns)}"}
  end

  defp expected(:range, _element, value) do
    {match?(
       %{first: first, last: last}
       when map_size(value) == 2 and is_integer(first) and is_integer(last) and first >= 0 and
              last >= first,
       value
     ), "%{first: first, last: last}, the last one not included"}
  end

  # ── Of the pointer, the keyboard and the layout ───────────────────────────

  defp expected(kind, _element, value) when kind in [:confirm, :focus, :blur, :copy],
    do: {value == %{}, "%{}"}

  defp expected(:pointer, _element, value) do
    {is_map(value) and value[:phase] in [:down, :move, :up] and
       numbers_in?(Map.delete(value, :phase), [:x, :y, :width, :height]),
     "%{phase: :down, x: x, y: y, width: width, height: height}, or with :move or :up"}
  end

  defp expected(:bounds, _element, value) do
    {numbers_in?(value, [:x, :y, :width, :height]), "%{x: x, y: y, width: width, height: height}"}
  end

  defp expected(:scroll, _element, value) do
    names = [:offset_y, :max_offset_y, :viewport_height, :content_height]
    {numbers_in?(value, names), "a map of numbers with #{inspect(names)}"}
  end

  defp expected(kind, _element, value) when kind in [:keydown, :keyup],
    do: {match?(%{key: key} when map_size(value) == 1 and is_binary(key), value), ~s(%{key: "a"})}

  # ── Of what is dragged ────────────────────────────────────────────────────

  defp expected(kind, _element, value) when kind in [:drag_start, :drag_end],
    do:
      {match?(%{drag_id: id} when map_size(value) == 1 and is_binary(id), value),
       ~s(%{drag_id: id})}

  defp expected(kind, %{type: :ui_drop_target}, value) do
    place = if is_map(value), do: Map.drop(value, [:paths, :refused]), else: value
    rest = if is_map(value), do: Map.take(value, [:paths, :refused]), else: nil

    {fits?, brings} =
      case {kind, rest} do
        {_drop, %{refused: reason} = rest} when map_size(rest) == 1 ->
          {kind in [:drag_enter, :drop] and is_atom(reason), "%{paths: paths, x: x, y: y}"}

        {kind, _paths} when kind in [:drag_enter, :drop] ->
          {match?(%{paths: paths} when is_list(paths), rest) and
             Enum.all?(rest.paths, &is_binary/1), "%{paths: paths, x: x, y: y}"}

        {_moved, _none} ->
          {rest == %{}, "%{x: x, y: y}"}
      end

    {fits? and numbers_in?(place, [:x, :y]), brings}
  end

  defp expected(kind, _element, value) when kind in [:drag_over, :drop] do
    {match?(
       %{drag_id: id, side: side}
       when map_size(value) == 2 and is_binary(id) and side in [:before, :after],
       value
     ), "%{drag_id: id, side: :before}, or with :after"}
  end

  # ── Of a button ───────────────────────────────────────────────────────────

  defp expected(:paste, _element, value) do
    fits? =
      case value do
        %{text: text, paths: paths} when map_size(value) == 2 and is_list(paths) ->
          (text == nil or is_binary(text)) and Enum.all?(paths, &is_binary/1)

        %{refused: reason} when map_size(value) == 1 ->
          is_atom(reason)

        _other ->
          false
      end

    {fits?, "%{text: text, paths: paths}, or %{refused: :too_large}"}
  end

  defp expected(:file, _element, value) do
    fits? =
      case value do
        {:ok, %{name: name, data: data} = file} when map_size(file) == 2 ->
          is_binary(name) and is_binary(data)

        :cancelled ->
          true

        {:error, reason} ->
          is_binary(reason)

        _other ->
          false
      end

    {fits?, "{:ok, %{name: name, data: data}}, :cancelled or {:error, text}"}
  end

  # ── Of a text surface ─────────────────────────────────────────────────────

  defp expected(kind, _element, value)
       when kind in [:transaction, :selection, :viewport, :caret, :geometry, :hit] do
    {name, shape, fits?} =
      case kind do
        :transaction -> {:transaction, "a Hob.Text.Transaction", &is_struct(&1, Text.Transaction)}
        :selection -> {:selections, "a list of Hob.Text.Selection", &all?(&1, Text.Selection)}
        :viewport -> {:viewport, "a Hob.Text.Viewport", &is_struct(&1, Text.Viewport)}
        :caret -> {:caret, "a Hob.Text.CaretGeometry", &is_struct(&1, Text.CaretGeometry)}
        :geometry -> {:ranges, "a list of Hob.Text.RangeGeometry", &all?(&1, Text.RangeGeometry)}
        :hit -> {:position, "a Hob.Text.Position", &is_struct(&1, Text.Position)}
      end

    {match?(
       %{^name => _fact, revision: revision} when map_size(value) == 2 and is_integer(revision),
       value
     ) and
       fits?.(value[name]), "a map with #{inspect(name)}, #{shape}, and :revision, a number"}
  end

  # A control of an extension's own.
  defp expected(_kind, _element, _value), do: true

  # ── Parts ─────────────────────────────────────────────────────────────────

  # A person can only change it to what it isn't.
  defp other_state(value, now), do: {value === not now, "#{not now}, as it is #{now} now"}

  defp one_of(value, offered), do: {value in offered, "one of #{inspect(offered)}"}

  defp enabled_option(%{disabled: true}), do: nil
  defp enabled_option(%{"disabled" => true}), do: nil
  defp enabled_option(%{value: value}), do: value
  defp enabled_option(%{"value" => value}), do: value
  defp enabled_option({_label, value}), do: value
  defp enabled_option(value), do: value

  defp rows(%{type: type, children: children}) do
    item = @rows[type]
    for %{type: ^item, attrs: %{id: id} = attrs} <- children, attrs[:disabled] != true, do: id
  end

  defp columns(%{children: children}, fits?),
    do:
      for(%{type: :ui_table_column, attrs: %{id: id} = attrs} <- children, fits?.(attrs), do: id)

  defp links(runs) when is_list(runs),
    do: for(%{} = run <- runs, link = Map.get(run, :link), do: link)

  defp links(_none), do: []

  defp lines?(%{type: :text_surface}), do: true
  defp lines?(%{attrs: attrs}), do: attrs[:multiline] == true and attrs[:newlines] != false

  defp text?(value), do: is_binary(value) and String.valid?(value)

  defp all?(value, struct), do: is_list(value) and Enum.all?(value, &is_struct(&1, struct))

  defp numbers?(value, count),
    do: is_list(value) and length(value) == count and Enum.all?(value, &is_number/1)

  defp numbers_in?(value, names) do
    is_map(value) and map_size(value) == length(names) and
      Enum.all?(names, &is_number(Map.get(value, &1)))
  end
end

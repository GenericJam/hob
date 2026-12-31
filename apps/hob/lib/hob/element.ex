defmodule Hob.Element do
  @moduledoc """
  Serializable element tree produced by `Hob.View` modules.
  """

  @type primitive :: String.t() | number() | atom()
  @type child :: t() | primitive()
  @type t :: %__MODULE__{type: atom(), attrs: keyword(), children: [child()]}

  defstruct [:type, attrs: [], children: []]

  @identified_tags MapSet.new(Hob.Schema.identified_tags())
  @item_drop_events [:"phx-item-drag-over", :"phx-item-drop"]

  @doc "Appends one child to an immutable element value."
  @spec append_child(t(), child()) :: t()
  def append_child(%__MODULE__{} = element, child) do
    %{element | children: element.children ++ [child]}
  end

  @doc "Adds or replaces one explicit style value on an immutable element."
  @spec put_style(t(), atom(), term()) :: t()
  def put_style(%__MODULE__{} = element, key, value) when is_atom(key) do
    styles = Keyword.get(element.attrs, :style, [])
    attrs = Keyword.put(element.attrs, :style, Keyword.put(styles, key, value))
    %{element | attrs: attrs}
  end

  @doc """
  Converts an element tree into plain serializable maps/lists.

  A text needn't be UTF-8, as the name of a file isn't always: what isn't is shown as `\uFFFD`. An ID
  must be, and raises `Hob.Element.RefusedError`: it would come back as another one.
  """
  @spec to_payload(t() | child()) :: map() | String.t()
  def to_payload(%__MODULE__{} = element) do
    validate_component_ids!(element)
    payload(element)
  end

  def to_payload(text) when is_binary(text), do: shown(text)
  def to_payload(value) when is_integer(value) or is_float(value) or is_atom(value), do: value

  defp payload(%__MODULE__{} = element) do
    attrs =
      element
      |> refuse_tags!()
      |> name_live_region()
      |> validated_primitive_attrs()
      |> normalize_class_attr()
      |> refuse_unreadable_names!(element.type)
      |> attrs_to_payload()
      |> put_extension_version(element.type)

    %{
      type: element.type,
      attrs: attrs,
      children: Enum.map(element.children, &payload/1)
    }
  end

  defp payload(value), do: to_payload(value)

  # `Hob.Window.Tree` has named them by now. A `Hob.View` would get a click it can't read.
  defp refuse_tags!(%__MODULE__{type: type, attrs: attrs} = element) do
    for {on, tag} when tag != nil <- attrs, name = Hob.Event.Tag.native_name(on, type) do
      raise ArgumentError, "#{on} on a #{type} is for a Hob.Window; a Hob.View takes #{name}"
    end

    element
  end

  # A live region is announced by its accessible name; without an explicit label that
  # name is the text inside it (`Hob.Accessibility.live_region_label/1`).
  defp name_live_region(%__MODULE__{attrs: attrs, children: children} = element)
       when is_list(attrs) do
    with true <- Keyword.has_key?(attrs, :accessibility_live),
         false <- Keyword.has_key?(attrs, :accessibility_label),
         label when label != "" <- Hob.Accessibility.live_region_label(children) do
      %{element | attrs: attrs ++ [accessibility_label: label]}
    else
      _unnamed -> element
    end
  end

  defp name_live_region(element), do: element

  defp put_extension_version(attrs, type) do
    case Enum.find(Hob.Schema.components(), &(&1.tag == type)) do
      %Hob.Schema.Component{extension: %Hob.Schema.Extension{version: version}} ->
        Map.put(attrs, :__extension_version__, version)

      _component_or_unknown ->
        attrs
    end
  end

  defp validated_primitive_attrs(%__MODULE__{type: :layer, children: [_child], attrs: attrs}) do
    attrs
    |> Map.new()
    |> Hob.Schema.validate_component_assigns!(:layer)
    |> Map.to_list()
  end

  defp validated_primitive_attrs(%__MODULE__{type: :layer}),
    do: raise(ArgumentError, "layer requires exactly one child")

  defp validated_primitive_attrs(%__MODULE__{type: :text_surface, attrs: attrs}) do
    attrs
    |> Map.new()
    |> Hob.Schema.validate_component_assigns!(:text_surface)
    |> Map.to_list()
  end

  defp validated_primitive_attrs(%__MODULE__{type: type, attrs: attrs})
       when type in [:div, :button, :span, :scroll, :list, :item, :input] do
    attrs_map = Map.new(attrs)

    observed? =
      Map.has_key?(attrs_map, :"phx-bounds-change") or Map.has_key?(attrs_map, :"phx-pointer")

    focused? =
      Map.get(attrs_map, :focus_request, 0) > 0 or
        Map.has_key?(attrs_map, :"phx-focus") or Map.has_key?(attrs_map, :"phx-blur")

    motion? = Map.get(attrs_map, :motion_request, 0) > 0
    drop_target? = Enum.any?(@item_drop_events, &Map.has_key?(attrs_map, &1))

    declarative_feature? =
      motion_attrs?(attrs_map) or Map.has_key?(attrs_map, :window_control) or
        Map.has_key?(attrs_map, :title) or item_drag_attrs?(attrs_map) or
        Map.get(attrs_map, :scrollbar) not in [nil, true, false]

    accessible? = Hob.Accessibility.metadata?(attrs_map)

    validate_interactive_feature_id!(type, attrs_map, observed?, focused?, motion?, drop_target?)

    if observed? or focused? or declarative_feature? or accessible? do
      attrs_map
      |> Hob.Schema.validate_component_assigns!(type)
      |> then(&Hob.Accessibility.validate_generic!(type, &1))
      |> Map.to_list()
    else
      attrs
    end
  end

  defp validated_primitive_attrs(%__MODULE__{attrs: attrs}), do: attrs

  defp motion_attrs?(attrs) do
    Enum.any?(Map.keys(attrs), &String.starts_with?(Atom.to_string(&1), "motion_"))
  end

  defp item_drag_attrs?(attrs) do
    Enum.any?(
      [
        :drag_id,
        :drag_label,
        :drag_image,
        :drop_axis,
        :"phx-item-drag-start",
        :"phx-item-drag-end"
      ] ++
        @item_drop_events,
      &Map.has_key?(attrs, &1)
    )
  end

  defp validate_interactive_feature_id!(_type, _attrs, false, false, false, false), do: :ok

  defp validate_interactive_feature_id!(type, attrs, observed?, _focused?, motion?, drop_target?),
    do: validate_feature_id!(type, attrs, observed?, motion?, drop_target?)

  defp validate_feature_id!(type, attrs, observed?, motion?, drop_target?) do
    unless is_binary(Map.get(attrs, :id)) and Map.get(attrs, :id) != "" do
      feature =
        cond do
          observed? -> "phx-bounds-change or phx-pointer"
          motion? -> "motion_request"
          drop_target? -> "phx-item-drag-over or phx-item-drop"
          true -> "focus behavior"
        end

      raise ArgumentError, "#{type} with #{feature} requires a non-empty string id"
    end
  end

  defp normalize_class_attr(attrs) do
    case Keyword.fetch(attrs, :class) do
      {:ok, class} when is_binary(class) ->
        %{style: class_style, unknown: unknown} = Hob.Tailwind.normalize(class)
        :ok = Hob.Tailwind.handle_unknown!(unknown)
        style = merge_styles(class_style, Keyword.get(attrs, :style, []))

        attrs
        |> Keyword.delete(:class)
        |> put_attr(:style, style, style != [])
        |> put_attr(:class, Enum.join(unknown, " "), unknown != [])

      _other ->
        attrs
    end
  end

  defp merge_styles(class_style, style) when is_list(style), do: Keyword.merge(class_style, style)

  defp merge_styles(class_style, style) when is_map(style),
    do: class_style |> Map.new() |> Map.merge(style) |> Map.to_list()

  defp put_attr(attrs, _key, _value, false), do: attrs
  defp put_attr(attrs, key, value, true), do: Keyword.put(attrs, key, value)

  defp validate_component_ids!(element) do
    _ids = collect_component_ids(element, MapSet.new())
    :ok
  end

  defp collect_component_ids(%__MODULE__{} = element, ids) do
    id = Keyword.get(element.attrs, :id)

    ids =
      if MapSet.member?(@identified_tags, element.type) or (is_binary(id) and id != "") do
        unless is_binary(id) and id != "" do
          raise ArgumentError, "#{element.type} requires a non-empty string id"
        end

        if MapSet.member?(ids, id) do
          raise ArgumentError, "duplicate Hob component id #{inspect(id)}"
        end

        MapSet.put(ids, id)
      else
        ids
      end

    Enum.reduce(element.children, ids, &collect_component_ids/2)
  end

  defp collect_component_ids(_primitive, ids), do: ids

  # The native side takes only UTF-8.
  defp shown(text), do: if(String.valid?(text), do: text, else: String.replace_invalid(text))

  # What the native side compares, or gives back in an event.
  @names MapSet.new(
           [:id, :parent_id, :drag_id, :drag_image, :selected, :selected_column] ++
             [:sort_column, :expanded, :reveal, :scroll_to] ++
             Keyword.values(Hob.Event.Tag.names())
         )
  # Of these the value is the ID of a choice, and not a text.
  @choices [:ui_dropdown_menu_item, :ui_select, :ui_combobox, :ui_radio_group, :ui_tabs]

  defp refuse_unreadable_names!(attrs, type) do
    for {key, value} <- attrs, name <- names(key, value, type) do
      if is_binary(name) and not String.valid?(name) do
        raise Hob.Element.RefusedError,
              "#{key} on a #{type} isn't UTF-8. Only a text may be anything, for it isn't " <>
                "given back. A file's path belongs in the tag, which carries any bytes"
      end
    end

    attrs
  end

  defp names(:value, value, type) when type in @choices, do: [value]

  defp names(:options, options, type) when type in @choices and is_list(options),
    do: Enum.map(options, &(is_map(&1) && &1[:value]))

  defp names(:runs, runs, :ui_rich_text) when is_list(runs), do: Enum.map(runs, & &1.link)
  defp names(key, value, _type), do: if(key in @names, do: List.wrap(value), else: [])

  defp attrs_to_payload(attrs) do
    attrs
    |> Enum.map(fn
      {:accessibility_checked, value} ->
        {:accessibility_checked, accessibility_checked_to_payload(value)}

      {key, value} ->
        {key, attr_value_to_payload(value)}
    end)
    |> Map.new()
  end

  defp accessibility_checked_to_payload(true), do: "true"
  defp accessibility_checked_to_payload(false), do: "false"
  defp accessibility_checked_to_payload(:mixed), do: "mixed"

  defp attr_value_to_payload({:rgb, color})
       when is_integer(color) and color in 0..0xFFFFFF,
       do: [:rgb, color]

  defp attr_value_to_payload({:rgba, color})
       when is_integer(color) and color in 0..0xFFFFFFFF,
       do: [:rgba, color]

  defp attr_value_to_payload(%Hob.Raster{} = raster), do: Hob.Raster.to_payload(raster)
  defp attr_value_to_payload(%Hob.ResourceRef{} = ref), do: Hob.ResourceRef.to_payload(ref)
  defp attr_value_to_payload(%Hob.Text.Buffer{ref: ref}), do: ref
  defp attr_value_to_payload(%Hob.Text.Position{} = position), do: Map.from_struct(position)
  defp attr_value_to_payload(%Hob.Text.Range{} = range), do: map_struct_values(range)

  defp attr_value_to_payload(%Hob.Text.InlineProjection{} = projection),
    do: map_struct_values(projection)

  defp attr_value_to_payload(%Hob.Text.BlockProjection{} = projection) do
    projection
    |> Map.from_struct()
    |> Map.update!(:placement, &Atom.to_string/1)
    |> Map.new(fn {key, value} -> {key, attr_value_to_payload(value)} end)
  end

  defp attr_value_to_payload(%Hob.Text.RichRun{} = run) do
    run
    |> Map.from_struct()
    |> Map.new(fn
      {key, value}
      when key in [:font_weight, :font_style, :underline_style] and not is_nil(value) and
             is_atom(value) ->
        {key, Atom.to_string(value)}

      {key, value} ->
        {key, attr_value_to_payload(value)}
    end)
  end

  defp attr_value_to_payload(%Hob.Text.StyleRun{} = run) do
    run
    |> Map.from_struct()
    |> Map.new(fn
      {key, value} when key in [:font_weight, :font_style] and is_atom(value) ->
        {key, Atom.to_string(value)}

      {key, value} ->
        {key, attr_value_to_payload(value)}
    end)
  end

  defp attr_value_to_payload(%Hob.Text.Decoration{} = decoration) do
    decoration
    |> Map.from_struct()
    |> Map.update!(:underline_style, &Atom.to_string/1)
    |> Map.new(fn {key, value} -> {key, attr_value_to_payload(value)} end)
  end

  defp attr_value_to_payload(value) when is_list(value) do
    Enum.map(value, fn
      {key, item} -> {key, attr_value_to_payload(item)}
      item -> attr_value_to_payload(item)
    end)
  end

  defp attr_value_to_payload(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> Enum.map(&if(is_binary(&1), do: shown(&1), else: &1))

  defp attr_value_to_payload(value) when is_binary(value), do: shown(value)

  # An option of a select, or a paint command.
  defp attr_value_to_payload(value) when is_map(value) and not is_struct(value) do
    Map.new(value, fn {key, item} -> {key, if(is_binary(item), do: shown(item), else: item)} end)
  end

  defp attr_value_to_payload(value), do: value

  defp map_struct_values(struct) do
    struct
    |> Map.from_struct()
    |> Map.new(fn {key, value} -> {key, attr_value_to_payload(value)} end)
  end
end

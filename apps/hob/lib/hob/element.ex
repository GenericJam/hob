defmodule Hob.Element do
  @moduledoc """
  Serializable element tree produced by `Hob.View` modules.
  """

  alias Hob.Element.Places
  alias Hob.ShownText

  @type primitive :: String.t() | number() | atom()
  @type child :: t() | primitive()
  @type t :: %__MODULE__{
          type: atom(),
          attrs: keyword(),
          children: [child()],
          place: Places.place() | nil
        }

  # `place` is where in the templates an element that scrolls was written (`Hob.Element.Places`).
  defstruct [:type, :place, attrs: [], children: []]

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

  A text may be any bytes, as the name of a file is: what isn't UTF-8, and a zero byte, is shown as
  `\uFFFD`. An ID may not, and raises `Hob.Element.RefusedError`: it would come back as another one. In a
  `Hob.Window` it may (`Hob.Element.Name`).
  """
  @spec to_payload(t() | child() | [child()]) :: map() | String.t()
  def to_payload(roots) when is_list(roots), do: roots |> around() |> to_payload()

  def to_payload(%__MODULE__{} = element) do
    validate_component_ids!(element)
    element |> Places.number() |> payload(nil)
  end

  def to_payload(text) when is_binary(text), do: ShownText.new(text)
  def to_payload(value) when is_number(value) or is_atom(value), do: to_string(value)

  def to_payload(value), do: not_shown!(value)

  @spec not_shown!(term()) :: no_return()
  defp not_shown!(value) do
    raise ArgumentError,
          "what stands between the tags must be an element, text, a number or an atom; turn " <>
            "anything else into text, as with to_string/1; it is #{Hob.ValueKind.name(value)}"
  end

  @doc "One element with these in it, one below the other: what a template with several at its root draws."
  @spec around([child()]) :: t()
  def around(roots) when is_list(roots),
    do: %__MODULE__{type: :div, attrs: [class: "flex flex-col"], children: List.flatten(roots)}

  # `scope` is the ID of the nearest element around it that has one.
  defp payload(%__MODULE__{} = element, scope) do
    element = %{element | attrs: Hob.Schema.text_ids(element.attrs)}
    :ok = Hob.Schema.validate_primitive_attrs!(element.attrs, element.type)

    attrs =
      element
      |> refuse_tags!()
      |> name_live_region()
      |> validated_primitive_attrs()
      |> normalize_class_attr(element.type)
      |> refuse_unreadable_names!(element.type)
      |> attrs_to_payload()
      |> put_extension_version(element.type)
      |> Places.put(element, scope)

    scope = attrs[:id] || scope

    %{
      type: element.type,
      attrs: attrs,
      # `nil` is nothing, as in HEEx: `{@note && @note.title}`.
      children: for(child <- element.children, child != nil, do: payload(child, scope))
    }
  end

  # Between tags a list has been flattened by now. One that is still there is a mistake.
  defp payload(value, _scope) when is_list(value), do: not_shown!(value)
  defp payload(value, _scope), do: to_payload(value)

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

  defp normalize_class_attr(attrs, type) do
    case Keyword.fetch(attrs, :class) do
      {:ok, class} ->
        text = Hob.Tailwind.join!(class, "#{type} :class")
        %{style: class_style, unknown: unknown} = Hob.Tailwind.normalize(text)
        :ok = Hob.Tailwind.handle_unknown!(unknown)
        style = merge_styles(class_style, attrs[:style])

        attrs
        |> Keyword.drop([:class, :style])
        |> put_attr(:style, style, style != [])
        |> put_attr(:class, Enum.join(unknown, " "), unknown != [])

      :error ->
        # The native side takes a style as a list, and none as no attribute.
        case Keyword.fetch(attrs, :style) do
          {:ok, nil} -> Keyword.delete(attrs, :style)
          {:ok, style} when is_map(style) -> Keyword.put(attrs, :style, Map.to_list(style))
          _list_or_none -> attrs
        end
    end
  end

  @doc """
  The style of a `class` with the value of `style=` over it, which wins as in HTML: a keyword list, a
  map, or `nil` for none.
  """
  @spec merge_styles(keyword(), keyword() | map() | nil) :: keyword()
  def merge_styles(class_style, nil), do: class_style

  def merge_styles(class_style, style) do
    :ok = check_style!(style, "style")
    over_class(class_style, Enum.to_list(style))
  end

  @doc false
  # Also of a style that is code yet. What `style=` says holds in the light and in the dark.
  @spec over_class(keyword(), keyword()) :: keyword()
  def over_class(class_style, style) do
    case Keyword.pop(class_style, :dark) do
      {nil, light} -> Keyword.merge(light, style)
      {dark, light} -> Keyword.merge(light, style) ++ [dark: Keyword.merge(dark, style)]
    end
  end

  @doc false
  # A style is a keyword list, or a map with atoms as its keys.
  @spec check_style!(term(), String.t()) :: :ok
  def check_style!(style, owner) do
    keyword? =
      if is_map(style) and not is_struct(style),
        do: Enum.all?(Map.keys(style), &is_atom/1),
        else: Keyword.keyword?(style)

    unless keyword? do
      raise ArgumentError,
            "#{owner} must be a keyword list or a map with atoms as keys; " <>
              "it is #{Hob.ValueKind.name(style)}"
    end

    :ok
  end

  defp put_attr(attrs, _key, _value, false), do: attrs
  defp put_attr(attrs, key, value, true), do: Keyword.put(attrs, key, value)

  defp validate_component_ids!(element) do
    _ids = collect_component_ids(element, MapSet.new())
    :ok
  end

  defp collect_component_ids(%__MODULE__{} = element, ids) do
    id = element.attrs |> Keyword.get(:id) |> Hob.Schema.id_text()

    ids =
      if MapSet.member?(@identified_tags, element.type) or (is_binary(id) and id != "") do
        unless is_binary(id) and id != "" do
          raise ArgumentError, "#{element.type} requires a non-empty string id"
        end

        if MapSet.member?(ids, id) do
          raise ArgumentError, twice(element, id)
        end

        MapSet.put(ids, id)
      else
        ids
      end

    Enum.reduce(element.children, ids, &collect_component_ids/2)
  end

  defp collect_component_ids(_primitive, ids), do: ids

  defp twice(element, id) do
    if Hob.Element.Name.own?(id),
      do: Hob.Template.OwnId.twice(element),
      else: "duplicate Hob component id #{inspect(id)}"
  end

  @event_names MapSet.new(Keyword.values(Hob.Event.Tag.names()))
  # What the native side compares, or gives back in an event.
  @names MapSet.union(
           @event_names,
           MapSet.new([:drag_image | Hob.Schema.id_attributes()])
         )
  @choices Hob.Element.Name.choices()

  defp refuse_unreadable_names!(attrs, type) do
    for {key, value} <- attrs, name <- names(key, value, type) do
      if is_binary(name) and not readable_name?(key, name) do
        raise Hob.Element.RefusedError,
              "#{key} on a #{type} isn't UTF-8, or has a zero byte in it. In a Hob.Window " <>
                "any bytes can be an id. In a Hob.View only a text may be, for it isn't given " <>
                "back: give a file a number or a hash of its path as its id"
      end
    end

    attrs
  end

  # `Hob.Event.Tag` begins the name of a tag with a zero byte. No screen reader gets one, as it does
  # an ID.
  defp readable_name?(key, name),
    do: if(key in @event_names, do: String.valid?(name), else: ShownText.plain?(name))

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

      # It is copied and not shown. `\uFFFD` in it would be a wrong text that nobody sees.
      {:clipboard_text, text} ->
        {:clipboard_text, text}

      # `Hob.Icon` made it.
      {name, drawn} when name in [:drawing, :drawings] ->
        {name, drawn}

      {key, value} ->
        {key, if(key in @event_names, do: value, else: attr_value_to_payload(value))}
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

  defp attr_value_to_payload(named) when is_tuple(named) and elem(named, 0) == :theme,
    do: named |> Hob.Theme.check!() |> Tuple.to_list()

  defp attr_value_to_payload(%Hob.Picture{} = picture), do: Hob.Picture.to_payload(picture)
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
    do: value |> Tuple.to_list() |> Enum.map(&if(is_binary(&1), do: ShownText.new(&1), else: &1))

  defp attr_value_to_payload(value) when is_binary(value), do: ShownText.new(value)

  # An option of a select, or a paint command.
  defp attr_value_to_payload(value) when is_map(value) and not is_struct(value) do
    Map.new(value, fn {key, item} -> {key, item_to_payload(item)} end)
  end

  defp attr_value_to_payload(value), do: value

  # A state of a style is a map again. Its colours go as they are, but a wrong name is told.
  defp item_to_payload(item) when is_binary(item), do: ShownText.new(item)

  defp item_to_payload(item) when is_tuple(item) and elem(item, 0) == :theme,
    do: Hob.Theme.check!(item)

  defp item_to_payload(item) when is_map(item) and not is_struct(item),
    do: Map.new(item, fn {key, item} -> {key, item_to_payload(item)} end)

  defp item_to_payload(item), do: item

  defp map_struct_values(struct) do
    struct
    |> Map.from_struct()
    |> Map.new(fn {key, value} -> {key, attr_value_to_payload(value)} end)
  end
end

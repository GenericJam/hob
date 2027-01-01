defmodule Hob.Window.Tree do
  @moduledoc """
  Makes of what `c:Hob.Window.render/1` returned the plain maps the native side takes.

  It is done as part of rendering, so that a tree with a mistake in it, such as an ID used twice,
  is treated like a `render/1` that raised.

  What a window can't do yet, and a control without the event it is for, is refused here by name
  (`Hob.Element.RefusedError`). It would look alive on the screen and do nothing.
  """

  alias Hob.Element
  alias Hob.Element.Name
  alias Hob.Element.RefusedError
  alias Hob.Event.Tag

  @triggers [:ui_dialog_trigger, :ui_popover_trigger, :ui_dropdown_menu_trigger]

  # What the native side reads of each element. The controls of `Hob.UI` check their own.
  @events Map.new(Hob.Schema.components(), &{&1.tag, Keyword.values(&1.events)})
  @border_widths for name <- Hob.Schema.styles(),
                     name |> Atom.to_string() |> String.match?(~r/^border_.*width$/),
                     do: name
  @containers [:div, :span, :scroll, :list, :item]
  # With a margin it would be as much too large.
  @fills [
    width: [:width, :margin, :margin_x, :margin_left, :margin_right],
    height: [:height, :margin, :margin_y, :margin_top, :margin_bottom]
  ]
  @border [border_color: [:theme, :border, 100]]
  @native_names Keyword.values(Tag.names())

  @doc """
  Several elements, or a text, are put into one (`Hob.Element.around/1`), and that has the attribute
  `__roots__`: nobody wrote it, so no message should name it. Anything else is left alone. Raises for an element the native side can't show, or
  one that waits for an event that would never come.
  """
  @spec encode(term()) :: term()
  def encode(%Element{} = root),
    do: root |> name_events() |> Element.to_payload() |> colour_borders() |> fill()

  def encode(roots) when is_list(roots) do
    tree = roots |> Element.around() |> encode()

    %{
      tree
      | attrs: Map.put(tree.attrs, :__roots__, true),
        children: Enum.map(tree.children, &let_shrink/1)
    }
  end

  def encode(text) when is_binary(text), do: encode([text])
  def encode(tree), do: tree

  defp name_events(%Element{type: type, attrs: attrs, children: children} = element) do
    for {name, value} when value != nil <- attrs, do: check_event!(name, type)
    element = %{element | attrs: Tag.put_names(attrs, type)}
    refuse_dead!(element)
    refuse_unnamed!(element)

    %{
      element
      | attrs: Name.put(element.attrs, type),
        children: Enum.map(children, &name_events/1)
    }
  end

  defp name_events(text), do: text

  # ── Borders ───────────────────────────────────────────────────────────────

  # A border without a colour is invisible, and a browser draws one. Controls have a colour for theirs.
  # It is done to the finished tree, where the classes are styles.
  defp colour_borders(%{type: type, attrs: attrs, children: children} = element) do
    children = Enum.map(children, &colour_borders/1)

    if attrs[:style] == nil or control?(type),
      do: %{element | children: children},
      else: %{
        element
        | attrs: Map.update!(attrs, :style, &in_modes(&1, fn style -> colour_border(style) end)),
          children: children
      }
  end

  defp colour_borders(text), do: text

  # The style for a dark app stands in the other one, and is a whole one.
  defp in_modes(style, fun) do
    case List.last(style) do
      {:dark, dark} -> fun.(List.keyreplace(style, :dark, 0, {:dark, fun.(dark)}))
      _light_only -> fun.(style)
    end
  end

  defp colour_border(style) do
    if Enum.any?(style, &border?/1) and not Keyword.has_key?(style, :border_color),
      do: @border ++ style,
      else: style
  end

  defp control?(type), do: type |> Atom.to_string() |> String.starts_with?("ui_")

  defp border?({name, [:px, width]}) when name in @border_widths, do: width > 0
  defp border?(_style), do: false

  # ── The root ──────────────────────────────────────────────────────────────

  # The outermost element fills the window, unless it has a size of its own. Else `flex-1` and
  # `overflow-y-auto` in it have nothing to go by: it grows with what is in it, out of the window,
  # where a browser's page would scroll.
  defp fill(%{type: type, attrs: attrs} = root) when type in @containers,
    do: %{
      root
      | attrs:
          Map.update(
            attrs,
            :style,
            fill_style([]),
            &in_modes(&1, fn style -> fill_style(style) end)
          )
    }

  defp fill(root), do: root

  defp fill_style(style) do
    if style[:position] == :absolute or style[:aspect_ratio] != nil,
      do: style,
      else: filled(for({side, own} <- @fills, not sized?(style, own), do: {side, :full}), style)
  end

  # Of several roots one with `h-full`, as below a menu bar, would be as high as the window all the same: it
  # doesn't get smaller than what is in it unless it is told to.
  defp let_shrink(%{type: type, attrs: %{style: style} = attrs} = root) when type in @containers,
    do: %{root | attrs: %{attrs | style: in_modes(style, &shrinking/1)}}

  defp let_shrink(root), do: root

  defp shrinking(style) do
    if style[:height] == :full and style[:min_height] == nil,
      do: [min_height: [:px, 0.0]] ++ style,
      else: style
  end

  # The lines of a grid, or of what wraps, would spread over the height nobody asked for.
  defp filled(sides, style) do
    lines? = style[:display] == :grid or style[:flex_wrap] in [:wrap, :wrap_reverse]

    if sides[:height] && lines? && !style[:align_content],
      do: sides ++ [align_content: :start] ++ style,
      else: sides ++ style
  end

  defp sized?(style, own), do: Enum.any?(own, &Keyword.has_key?(style, &1))

  # ── Events ────────────────────────────────────────────────────────────────

  defp check_event!(name, type) do
    older? = name in @native_names
    event = if older?, do: name, else: Tag.native_name(name, type)

    cond do
      not Tag.event?(name) -> :ok
      !event -> raise RefusedError.not_heard(name, type)
      event not in Map.get(@events, type, [event]) -> raise RefusedError.never_sent(name, type)
      older? -> raise RefusedError.older(name, type)
      true -> :ok
    end
  end

  # These do nothing without an event, and may be written without it.
  defp refuse_dead!(%Element{type: type, attrs: attrs, children: children} = overlay)
       when type in [:ui_dialog, :ui_popover, :ui_dropdown_menu] do
    trigger? = Enum.any?(children, &match?(%Element{type: trigger} when trigger in @triggers, &1))

    if attrs[:"phx-change"] == nil and trigger? do
      raise RefusedError,
            "the trigger of a #{type} that has no on_change: it would never open; add " <>
              "on_change={...}, and set open by what it brings"
    end

    if type == :ui_dropdown_menu, do: refuse_dead_items!(overlay)
  end

  defp refuse_dead!(%Element{type: :ui_drop_target, attrs: attrs}) do
    if attrs[:"phx-drop"] == nil do
      raise RefusedError, "a ui_drop_target that has no on_drop: what is dropped would be lost"
    end
  end

  defp refuse_dead!(%Element{type: :ui_button, attrs: attrs}) do
    case {attrs[:clipboard_text], attrs[:"phx-clipboard-write"]} do
      {text, nil} when text != nil ->
        raise RefusedError,
              "clipboard_text on a ui_button that has no on_copy: nothing would be copied"

      {nil, event} when event != nil ->
        raise RefusedError,
              "on_copy on a ui_button without clipboard_text: there is nothing to copy"

      _both_or_none ->
        :ok
    end
  end

  defp refuse_dead!(%Element{type: :ui_input, attrs: attrs}) do
    case {breaks_lines?(attrs), attrs[:submit_policy] == "newline", attrs[:"phx-submit"]} do
      {true, false, nil} ->
        raise RefusedError,
              "multiline on a ui_input that has no on_submit: Enter would do nothing; give it " <>
                "one, or submit_policy=\"newline\""

      {true, true, event} when event != nil ->
        raise RefusedError,
              "on_submit on a ui_input with submit_policy=\"newline\": Enter makes a new line " <>
                "there, and never submits"

      _enter_does_one_thing ->
        :ok
    end
  end

  defp refuse_dead!(%Element{type: :text_surface, attrs: attrs}) do
    if attrs[:"phx-range-geometry-change"] != nil and attrs[:geometry_ranges] == nil do
      raise RefusedError,
            "on_geometry on a text_surface without geometry_ranges: there is nothing to tell of"
    end
  end

  defp refuse_dead!(%Element{type: type, attrs: attrs}) do
    if attrs[:drag_id] == nil and dragged?(attrs) do
      raise RefusedError,
            "on_drag_start or on_drag_end on a #{type} without a drag_id: it can't be dragged"
    end
  end

  defp refuse_dead_items!(%Element{attrs: attrs, children: children}) do
    if attrs[:"phx-select"] == nil and Enum.any?(children, &enabled_item?/1) do
      raise RefusedError,
            "an item of a ui_dropdown_menu that has no on_select: choosing it would do nothing; " <>
              "give the menu one, or disable the item"
    end
  end

  defp enabled_item?(%Element{type: :ui_dropdown_menu_item, attrs: attrs}),
    do: attrs[:disabled] != true

  defp enabled_item?(_trigger), do: false

  defp dragged?(attrs),
    do: attrs[:"phx-item-drag-start"] != nil or attrs[:"phx-item-drag-end"] != nil

  # A field without line breaks is like a single-line one, where nobody expects more of Enter.
  defp breaks_lines?(attrs), do: attrs[:multiline] == true and attrs[:newlines] != false

  # The native side follows these by the element's ID.
  @followed_by_id [
    on_pointer: :"phx-pointer",
    on_bounds: :"phx-bounds-change",
    on_drag_over: :"phx-item-drag-over",
    on_drop: :"phx-item-drop"
  ]
  @followed_by_id_on_button [on_focus: :"phx-focus", on_blur: :"phx-blur"]

  defp refuse_unnamed!(%Element{type: type, attrs: attrs}) do
    followed = if type == :button, do: @followed_by_id_on_button, else: []

    for {on, name} <- followed ++ @followed_by_id, attrs[name] != nil, attrs[:id] in [nil, ""] do
      raise RefusedError, "#{on} on a #{type} without an id; give the element one"
    end
  end
end

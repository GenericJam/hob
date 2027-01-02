defmodule Hob.Inspector.Model do
  @moduledoc false
  # The window as an agent sees it: each laid-out element joined with its rendered tree
  # node (attributes and ancestors), and the state derived from both: visibility,
  # enabled, checked, selected, value, focus, editability, role and accessible name.

  # Tags whose own role an element has unless it sets `accessibility_role`.
  @tag_roles %{
    ui_button: "button",
    ui_checkbox: "checkbox",
    ui_switch: "switch",
    ui_input: "textbox",
    text_input: "textbox",
    ui_select: "combobox",
    ui_select_option: "option",
    ui_combobox: "combobox",
    ui_slider: "slider",
    ui_progress: "progressbar",
    ui_radio_group: "radiogroup",
    ui_radio_option: "radio",
    ui_tabs: "tablist",
    ui_tab: "tab",
    ui_accordion_item: "button",
    ui_dialog: "dialog",
    ui_dropdown_menu_item: "menuitem",
    field_button: "button",
    button: "button",
    ui_virtual_collection: "list",
    ui_virtual_item: "listitem",
    ui_virtual_list: "listbox",
    ui_virtual_list_item: "option",
    ui_tree: "tree",
    ui_tree_item: "treeitem",
    ui_data_table: "grid",
    ui_table_row: "row",
    ui_code_viewer: "listbox",
    ui_code_line: "option",
    ui_sidebar_item: "button",
    img: "img",
    scroll: "scrollable"
  }

  # Collections that render only the items in view (`Hob.UI.virtual_collection/1`, the
  # uniform lists, and a sidebar's groups), and the type of their items.
  @lazy_items %{
    ui_virtual_collection: :ui_virtual_item,
    ui_virtual_list: :ui_virtual_list_item,
    ui_tree: :ui_tree_item,
    ui_data_table: :ui_table_row,
    ui_code_viewer: :ui_code_line,
    ui_sidebar: :ui_sidebar_group
  }

  # Owned option elements drawn by a control outside the rendered Elixir tree.
  @part_types %{
    ui_select: :ui_select_option,
    ui_combobox: :ui_select_option,
    ui_radio_group: :ui_radio_option,
    ui_tabs: :ui_tab
  }

  # Roles whose name comes from the text inside them when they have no label.
  @named_by_content ~w(button link tab menuitem option checkbox radio switch heading cell
                       row listitem treeitem tooltip dialog alert status)

  @editable [:ui_input, :text_input]

  # What is disabled with the element it belongs to: the rows of a list, the parts of an
  # accordion, the items and options of a control.
  @belongs_to %{
    ui_virtual_list_item: :ui_virtual_list,
    ui_table_row: :ui_data_table,
    ui_tree_item: :ui_tree,
    ui_code_line: :ui_code_viewer,
    ui_accordion_item: :ui_accordion,
    ui_dropdown_menu_item: :ui_dropdown_menu,
    ui_radio_option: :ui_radio_group,
    ui_tab: :ui_tabs,
    ui_select_option: [:ui_select, :ui_combobox]
  }

  # Controls answer for themselves: one in a disabled list or accordion takes its clicks. So does
  # anything with an event of its own.
  @controls ~w(ui_button ui_checkbox ui_switch ui_input text_input text_surface ui_select
               ui_combobox ui_slider ui_radio_group ui_tabs ui_accordion ui_virtual_list ui_data_table
               ui_tree ui_code_viewer ui_popover ui_dialog ui_dropdown_menu ui_pan_zoom
               ui_sidebar_item)a

  # What is in these isn't disabled with them, though it is drawn in them.
  @holders [:ui_accordion_item, :ui_popover_content, :ui_dialog_content]

  @doc false
  def build(layout, tree) do
    nodes = tree |> Hob.Theme.tree_in(Map.get(layout, :appearance, :light)) |> index_tree()
    viewport = {0.0, 0.0, layout.width / 1, layout.height / 1}

    {laid_out, nodes} = place_parts(layout.elements, nodes)

    elements =
      laid_out
      |> Enum.map(&enrich(&1, nodes, viewport))
      |> with_states(nodes, palette(layout))
      |> Enum.sort_by(& &1.order)

    # Open dialogs in paint order (outermost first, topmost last), from what was laid out.
    dialogs = for %{type: :ui_dialog, index: index} <- elements, do: index

    %{
      frame: layout.frame,
      viewport: viewport,
      elements: elements,
      nodes: nodes,
      dialogs: dialogs,
      # Whether anything in the window has keyboard focus, a recorded element or not.
      focus: Map.get(layout, :focus, Enum.any?(elements, & &1.focused))
    }
  end

  @doc "The fields of an element an agent reads (no internals)."
  def public(element) do
    element
    |> Map.drop([
      :attrs,
      :ancestors,
      :clip,
      :visible_rect,
      :type,
      :content,
      :masked,
      :color,
      :font_size,
      :font_weight,
      :background
    ])
    |> Map.reject(fn {_key, value} -> value in [nil, []] end)
  end

  @doc "A short name for messages: `button \"Save\" #save`."
  def describe(%{} = element) do
    role = element[:role] || element[:tag]

    [
      role,
      element[:name] && inspect(element.name),
      element[:id] && "##{element.id}"
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  @doc """
  The accessibility nodes under tree position `root`: visible elements with a role (with
  their name, state and children) and text runs; elements without a role give way to
  their children. Text a named element already says is left out of it.

  `include_live_regions: true` also retains geometrically off-screen live regions for
  OS accessibility comparison. CSS-hidden and unrendered regions remain excluded.
  """
  def aria(model, root, opts \\ []) do
    children =
      model.nodes
      |> Enum.group_by(fn {_index, node} -> List.first(node.ancestors) end, &elem(&1, 0))
      |> Map.new(fn {parent, indices} -> {parent, Enum.sort(indices)} end)

    by_index = Map.new(model.elements, &{&1.index, &1})

    live_states =
      if opts[:include_live_regions],
        do: Map.new(model.elements, &{&1.index, &1.interaction})

    aria_nodes(root, children, by_index, model.nodes, live_states)
  end

  defp aria_nodes(index, children, by_index, nodes, live_states) do
    inner = fn ->
      Enum.flat_map(
        children[index] || [],
        &aria_nodes(&1, children, by_index, nodes, live_states)
      )
    end

    case by_index[index] do
      # Not laid out: a text node that isn't drawn says nothing; a wrapper may hold some.
      nil ->
        if match?(%{type: :text}, nodes[index]), do: [], else: inner.()

      # An accordion item is laid out as its header: its content can be in view without it.
      %{visible: false, type: :ui_accordion_item} ->
        inner.()

      %{visible: false} = element ->
        offscreen_aria(element, inner, nodes, live_states)

      %{role: "text"} = element ->
        text_node(element)

      %{role: nil} ->
        inner.()

      %{type: :ui_dialog} = element ->
        dialog_nodes(element, children, by_index, nodes, live_states)

      element ->
        [aria_node(element, unsaid(inner.(), element.name || ""))]
    end
  end

  @doc """
  The ids of the elements `aria/3` leaves out only because they are scrolled out of view: laid
  out with a size, not hidden by a style, and with an id no other element has. A platform's tree
  has them, for a screen reader scrolls to them.
  """
  @spec out_of_view(map()) :: MapSet.t(String.t())
  def out_of_view(model) do
    states = Map.new(model.elements, &{&1.index, &1[:interaction]})
    uses = Enum.frequencies_by(model.elements, & &1.id)

    for %{visible: false, id: id} = element when is_binary(id) <- model.elements,
        uses[id] == 1,
        element.width > 0 and element.height > 0,
        not Enum.any?([element.index | element.ancestors], &invisible?(&1, model.nodes, states)),
        into: MapSet.new(),
        do: id
  end

  defp offscreen_aria(_element, _inner, _nodes, nil), do: []

  defp offscreen_aria(element, inner, nodes, held) do
    cond do
      Enum.any?([element.index | element.ancestors], &invisible?(&1, nodes, held)) ->
        []

      element[:role] != nil and element[:live] in [:polite, :assertive, "polite", "assertive"] ->
        [aria_node(element, unsaid(inner.(), element.name || ""))]

      true ->
        # An off-screen wrapper can contain an independently exposed live region.
        inner.()
    end
  end

  # An open dialog: its content and its close button are inside it, its trigger stays
  # where it is in the page, and it is modal (the rest of the window takes no input while
  # it is open).
  defp dialog_nodes(dialog, children, by_index, nodes, live_states) do
    {triggers, inside} =
      Enum.split_with(children[dialog.index] || [], &(nodes[&1].type == :ui_dialog_trigger))

    under = fn indices ->
      Enum.flat_map(indices, &aria_nodes(&1, children, by_index, nodes, live_states))
    end

    node = dialog |> aria_node(unsaid(under.(inside), dialog.name || "")) |> Map.put(:modal, true)
    under.(triggers) ++ [node]
  end

  defp text_node(element) do
    case {squish(element[:text] || ""), element[:truncated]} do
      {"", _truncated} -> []
      {text, true} -> [%{role: "text", name: text, truncated: true}]
      {text, _truncated} -> [%{role: "text", name: text}]
    end
  end

  defp unsaid(nodes, said),
    do: Enum.reject(nodes, &(&1.role == "text" and String.contains?(said, &1.name)))

  defp aria_node(element, children) do
    %{
      role: element.role,
      name: element.name,
      description: element.description,
      id: element.id,
      checked: element.checked,
      selected: element.selected,
      expanded: element.expanded,
      live: element[:live],
      focused: element.focused || nil,
      enabled: if(element.enabled, do: nil, else: false),
      value: if(element.role in ~w(textbox combobox slider progressbar), do: element.value),
      options: if(element.type in [:ui_select, :ui_combobox], do: options(element)),
      children: children
    }
    |> Map.reject(fn {_key, value} -> value in [nil, []] end)
  end

  @doc """
  A control's declared options (`ui_select`, `ui_combobox`, `ui_radio_group`, `ui_tabs`),
  each `%{label:, value:}` (with `disabled: true` when disabled), in order; `[]` for other
  elements.
  """
  def options(%{type: type, attrs: attrs})
      when type in [:ui_select, :ui_combobox, :ui_radio_group, :ui_tabs],
      do: Enum.map(attrs[:options] || [], &option/1)

  def options(_element), do: []

  defp option(%{label: label, value: value, disabled: true}),
    do: %{label: label, value: value, disabled: true}

  defp option(%{"label" => label, "value" => value, "disabled" => true}),
    do: %{label: label, value: value, disabled: true}

  defp option(%{label: label, value: value}), do: %{label: label, value: value}
  defp option(%{"label" => label, "value" => value}), do: %{label: label, value: value}
  defp option({label, value}), do: %{label: label, value: value}
  defp option(value) when is_binary(value), do: %{label: value, value: value}

  ## State styles

  # The order gpui lays state styles over each other: a later one wins.
  @state_order [
    :focus_within,
    :focus,
    :focus_visible,
    :group_hover,
    :hover,
    :group_active,
    :active
  ]

  # Each element's declared state styles (`states`, as `Hob.StateStyle.describe/1` gives
  # them), the states that hold now (`interaction`: its own as recorded, and its groups'
  # from the group's element) and, where a state style hides it or an ancestor
  # (`visibility: :hidden`), `visible: false`: it keeps its place but isn't drawn.
  defp with_states(elements, nodes, palette) do
    by_index = Map.new(elements, &{&1.index, &1})
    held = Map.new(elements, &{&1.index, interaction(&1, nodes, by_index)})

    Enum.map(elements, fn element ->
      hidden? =
        Enum.any?([element.index | element.ancestors], &invisible?(&1, nodes, held))

      element
      |> Map.put(:states, Hob.StateStyle.describe(states(nodes[element.index]), palette))
      |> Map.put(:colors, Hob.Theme.describe(style(nodes[element.index]), palette))
      |> Map.put(:interaction, held[element.index])
      |> Map.update!(:visible, &(&1 and not hidden?))
      |> resolve_background(nodes[element.index], held[element.index], palette)
    end)
  end

  # The background a state paints over the recorded (base) one, so what reads it (the
  # contrast audit) sees the element as it is drawn now.
  defp resolve_background(element, node, holding, palette) do
    node
    |> held_refinements(holding || [])
    |> Enum.reduce(element, fn {_state, refinement}, element ->
      case refinement do
        %{background: color} -> Map.put(element, :background, rgba(color, palette))
        _other -> element
      end
    end)
  end

  defp held_refinements(node, holding) do
    node
    |> states()
    |> Enum.filter(fn {state, _refinement} -> Hob.StateStyle.variant(state) in holding end)
    |> Enum.sort_by(fn {state, _refinement} -> state_rank(state) end)
  end

  # The named colours as the window has them now (`Hob.Theme`).
  defp palette(%{palette: [_ | _] = colors}),
    do: Map.new(colors, fn {name, rgba} -> {String.to_existing_atom(name), rgba} end)

  defp palette(_layout) do
    {:ok, none} = Hob.Theme.parse(nil)
    Hob.Theme.palette(:light, none)
  end

  defp rgba({:theme, _name, _percent} = color, palette),
    do: rgba({:rgba, Hob.Theme.drawn(color, palette)}, palette)

  defp rgba({:rgb, rgb}, palette), do: rgba({:rgba, rgb * 256 + 255}, palette)
  defp rgba([:theme, name, percent], palette), do: rgba({:theme, name, percent}, palette)
  defp rgba([unit, value], palette), do: rgba({unit, value}, palette)

  defp rgba({:rgba, value}, _palette) do
    <<r, g, b, a>> = <<value::32>>
    Enum.map([r, g, b, a], &(&1 / 255))
  end

  defp interaction(element, nodes, by_index) do
    node = nodes[element.index]

    groups =
      for {state, _refinement} <- states(node),
          {kind, group} = group_state(state),
          kind != nil,
          ancestor = Enum.find(node.ancestors, &(style(nodes[&1])[:group] == group)),
          kind in (get_in(by_index, [ancestor, :interaction]) || []),
          do: Hob.StateStyle.variant(state)

    (element[:interaction] || []) ++ groups
  end

  defp group_state({:group_hover, name}), do: {"hover", name}
  defp group_state({:group_active, name}), do: {"active", name}
  defp group_state(:group_hover), do: {"hover", true}
  defp group_state(:group_active), do: {"active", true}
  defp group_state(_state), do: {nil, nil}

  defp invisible?(index, nodes, held) do
    node = nodes[index]
    holding = held[index] || []

    visibility =
      node
      |> held_refinements(holding)
      |> Enum.reduce(style(node)[:visibility], fn {_state, refinement}, visibility ->
        Map.get(refinement, :visibility, visibility)
      end)

    visibility == :hidden
  end

  defp state_rank({state, _group}), do: state_rank(state)
  defp state_rank(state), do: Enum.find_index(@state_order, &(&1 == state))

  defp states(node) do
    case style(node)[:states] do
      states when is_map(states) -> states
      _none -> %{}
    end
  end

  defp style(%{attrs: %{style: style}}) when is_list(style) or is_map(style), do: Map.new(style)
  defp style(_node), do: %{}

  @doc "Whether `element` is `ancestor` or inside it in the rendered tree."
  def inside?(element, ancestor),
    do: element.index == ancestor.index or ancestor.index in element.ancestors

  ## Lazily rendered collections

  @doc """
  What the tree has in the items of lazy collections that aren't drawn (a virtual list
  renders only the items in view, and those around them): an element for each node
  inside such an item, laid out nowhere (no size, `visible: false`), with `reveal`: the
  tree positions of the `collection` to scroll and of the `item` to scroll it to
  (`item_position/2` says which of its items that is). The outermost undrawn item when
  they nest: it has to be drawn first.
  """
  def offstage(model) do
    laid_out = MapSet.new(model.elements, & &1.index)
    viewport = model.viewport

    for {index, node} <- model.nodes,
        not MapSet.member?(laid_out, index),
        reveal = undrawn_item(model.nodes, laid_out, [index | node.ancestors]) do
      %{
        index: index,
        id: nil,
        tag: Atom.to_string(node.type),
        x: 0.0,
        y: 0.0,
        width: 0.0,
        height: 0.0,
        order: -1,
        # What it would record drawn: a click handler reads as a button.
        features: if(Map.has_key?(node.attrs, :"phx-click"), do: ["click"], else: []),
        role: nil,
        label: nil,
        text: if(node.type == :text, do: node.content)
      }
      |> enrich(model.nodes, viewport)
      |> Map.put(:reveal, reveal)
    end
  end

  # The outermost drawn lazy collection along `chain` (a node and its ancestors, nearest
  # first) whose item on it isn't drawn.
  defp undrawn_item(nodes, laid_out, chain) do
    chain
    |> Enum.reverse()
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find_value(fn [collection, item] ->
      item_type = @lazy_items[nodes[collection].type]

      if item_type != nil and nodes[item].type == item_type and
           MapSet.member?(laid_out, collection) and not MapSet.member?(laid_out, item),
         do: %{collection: collection, item: item}
    end)
  end

  @doc """
  Where an `offstage/1` element's item is among its collection's items, from 0 (the
  collection's other children, a table's columns, aren't items).
  """
  def item_position(model, %{reveal: %{collection: collection, item: item}}) do
    item_type = @lazy_items[model.nodes[collection].type]

    Enum.count(model.nodes, fn {index, node} ->
      index < item and node.type == item_type and List.first(node.ancestors) == collection
    end)
  end

  ## The rendered tree

  # Numbers the payload as the native renderer does (pre-order; every element and every
  # bare text child counts one; a <text> element's own string is part of it) and keeps
  # each node's type, attributes, ancestors and text content.
  defp index_tree(tree) do
    {_next, nodes, _text} = walk(tree, 0, [], %{})
    nodes
  end

  # A rich text's text is its content, as a <text>'s is.
  defp walk(%{type: :ui_rich_text, attrs: %{text: text} = attrs}, index, ancestors, nodes)
       when is_binary(text) do
    node = tree_node(:ui_rich_text, attrs, ancestors, text)

    {index + 1, Map.put(nodes, index, node),
     if(displayed?(:ui_rich_text, attrs), do: text, else: "")}
  end

  defp walk(%{type: :text, attrs: attrs, children: children}, index, ancestors, nodes) do
    # Numbers and atoms are text there too (`Message {n}`), as natively.
    text =
      children
      |> Enum.filter(&(is_binary(&1) or is_number(&1) or is_atom(&1)))
      |> Enum.map_join(&to_string/1)

    node = tree_node(:text, attrs, ancestors, text)
    {index + 1, Map.put(nodes, index, node), if(displayed?(:text, attrs), do: text, else: "")}
  end

  defp walk(%{type: type, attrs: attrs, children: children}, index, ancestors, nodes) do
    {next, nodes, texts} =
      Enum.reduce(children, {index + 1, nodes, []}, fn child, {at, nodes, texts} ->
        {next, nodes, text} = walk(child, at, [index | ancestors], nodes)
        {next, nodes, [text | texts]}
      end)

    content = texts |> Enum.reverse() |> Enum.reject(&(&1 == "")) |> Enum.join(" ")
    node = tree_node(type, attrs, ancestors, content)
    # Text that nobody ever sees is no part of its container's name (as natively).
    {next, Map.put(nodes, index, node), if(displayed?(type, attrs), do: content, else: "")}
  end

  defp walk(text, index, ancestors, nodes) when is_binary(text),
    do: {index + 1, Map.put(nodes, index, tree_node(:text, %{}, ancestors, text)), text}

  defp walk(value, index, ancestors, nodes) when is_number(value) or is_atom(value),
    do: walk(to_string(value), index, ancestors, nodes)

  defp walk(_other, index, _ancestors, nodes), do: {index, nodes, ""}

  defp displayed?(type, %{style: style}) when is_list(style),
    do: Hob.Window.Shown.ever_seen?(type, style)

  defp displayed?(_type, _attrs), do: true

  # A rendered node: its type, attributes, ancestors (nearest first) and text content.
  defp tree_node(type, attrs, ancestors, content),
    do: %{type: type, attrs: attrs, ancestors: ancestors, content: content}

  # An open select's options are drawn outside the rendered tree, each recorded with its
  # select (`owner`): each becomes a node of its own inside the select, numbered past the
  # tree's positions, with the option's attributes (`disabled`, and `selected` for the
  # application's value).
  #
  # An open popup menu (a text field's context menu, a dropdown menu's panel) is drawn
  # outside the tree too: it is recorded with its own number as `index` and its items
  # with that number as `owner`. The menu becomes a node of the window's root, its items
  # nodes inside it.
  defp place_parts(elements, nodes) do
    next = (nodes |> Map.keys() |> Enum.max(fn -> -1 end)) + 1

    {menus, next} =
      elements
      |> Enum.filter(&(&1.tag == "popup_menu"))
      |> Enum.map_reduce(next, fn menu, index -> {{menu.index, index}, index + 1} end)

    menus = Map.new(menus)
    root = if is_map_key(nodes, 0), do: [0], else: []

    {elements, {nodes, _next}} =
      Enum.map_reduce(elements, {nodes, next}, fn
        %{tag: "popup_menu"} = menu, {nodes, index} ->
          at = menus[menu.index]
          node = tree_node(:popup_menu, %{}, root, "")
          {%{menu | index: at}, {Map.put(nodes, at, node), index}}

        %{tag: "popup_menu_item", owner: owner} = item, {nodes, index}
        when is_map_key(menus, owner) ->
          {selected, features} = Enum.split_with(item.features, &(&1 == "selected"))

          # Only a checked item is recorded as a `menuitemcheckbox`.
          attrs =
            %{disabled: "click" not in features}
            |> put_if(:checked, item[:role] == "menuitemcheckbox")
            |> put_if(:selected, selected != [])

          node = tree_node(:popup_menu_item, attrs, [menus[owner] | root], item.label)
          item = %{item | index: index, owner: nil, features: features}
          {item, {Map.put(nodes, index, node), index + 1}}

        %{tag: "popup_menu_item"} = item, {nodes, index} ->
          # Its menu wasn't recorded (cut off): an item of no menu.
          node = tree_node(:popup_menu_item, %{}, root, item.label)
          item = %{item | index: index, owner: nil, features: item.features -- ["selected"]}
          {item, {Map.put(nodes, index, node), index + 1}}

        # A dialog's close button, which the dialog draws itself: a part of the dialog.
        %{tag: "dialog_close", owner: owner} = close, {nodes, index}
        when is_map_key(nodes, owner) ->
          node = tree_node(:dialog_close, %{id: close.id}, [owner | nodes[owner].ancestors], "")
          {%{close | index: index, owner: nil}, {Map.put(nodes, index, node), index + 1}}

        # A button that a field draws itself: to show a password, to clear the text.
        %{tag: "field_button", owner: owner} = button, {nodes, index}
        when is_map_key(nodes, owner) ->
          node = tree_node(:field_button, %{}, [owner | nodes[owner].ancestors], button.label)
          {%{button | index: index, owner: nil}, {Map.put(nodes, index, node), index + 1}}

        %{owner: owner} = part, {nodes, index} when is_map_key(nodes, owner) ->
          parent = nodes[owner]
          attrs = part_attrs(parent, part[:value])
          type = part_type(part, parent.type)
          node = tree_node(type, attrs, [owner | parent.ancestors], part.label)
          {%{part | index: index}, {Map.put(nodes, index, node), index + 1}}

        element, acc ->
          {element, acc}
      end)

    {elements, nodes}
  end

  defp put_if(attrs, key, holds?), do: if(holds?, do: Map.put(attrs, key, true), else: attrs)

  defp part_type(%{tag: "ui_radio_option"}, _parent_type), do: :ui_radio_option
  defp part_type(%{tag: "ui_tab"}, _parent_type), do: :ui_tab
  defp part_type(%{tag: "ui_select_option"}, _parent_type), do: :ui_select_option
  defp part_type(_part, parent_type), do: Map.get(@part_types, parent_type, :ui_select_option)

  defp part_attrs(parent, value) do
    option = Enum.find(options(parent), &(&1.value == value))
    selected? = parent.attrs[:value] == value

    base = %{
      value: value,
      disabled: (option && option[:disabled]) == true
    }

    if parent.type == :ui_radio_group,
      do: Map.put(base, :checked, selected?),
      else: Map.put(base, :selected, if(selected?, do: true))
  end

  ## Elements

  defp enrich(element, nodes, viewport) do
    node = Map.get_lazy(nodes, element.index, fn -> tree_node(nil, %{}, [], "") end)
    attrs = node.attrs
    type = node.type || tag_atom(element.tag)
    disabled = disabled?(node, nodes)
    clip = clip(element[:clip]) || viewport
    visible_rect = element |> rect() |> intersect(clip) |> intersect(viewport)
    role = role(element, attrs, type)
    label = label(element, attrs)

    element
    |> Map.drop([:scrollbar, :scrollbar_x])
    |> Map.merge(%{
      # Text runs and images are laid out without their id; the tree has it.
      id: element.id || attrs[:id],
      scroll: scroll(element),
      type: type,
      attrs: attrs,
      ancestors: node.ancestors,
      content: if(element[:text], do: element.text, else: node.content),
      # A text run drawn cut short: `text` and the name are still its whole string.
      truncated: if(element[:truncated] == true, do: true),
      clip: clip,
      visible_rect: visible_rect,
      role: role,
      label: label,
      name: name(element, role, label, node.content, attrs),
      description: description(attrs, label),
      visible: visible_rect != nil,
      enabled: not disabled,
      checked: checked(attrs, role),
      selected: selected(attrs),
      expanded: expanded(node, nodes),
      live: attrs[:accessibility_live],
      masked: type == :ui_input and flag(attrs[:masked]) == true,
      value: value(element, type, attrs),
      editable: editable(type, disabled, attrs),
      focused: focused(element, type),
      pan_zoom: pan_zoom(element[:pan_zoom])
    })
  end

  # A pan/zoom viewport's view as it is drawn (`Hob.UI.pan_zoom/1`).
  defp pan_zoom([pan_x, pan_y, scale, zoom]),
    do: %{pan_x: pan_x, pan_y: pan_y, scale: scale, zoom: zoom}

  defp pan_zoom(_none), do: nil

  # A scroll container's offset and how far it can scroll (`[x, y]` window points each),
  # and the thumbs of its scrollbars, `[x, y, width, height]`, while they are drawn.
  defp scroll(%{scroll: [x, y, max_x, max_y]} = element) do
    %{
      offset: [x, y],
      max: [max_x, max_y],
      thumb: element[:scrollbar],
      thumb_x: element[:scrollbar_x]
    }
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp scroll(_element), do: nil

  # As the native side names it, for one that isn't drawn.
  defp label(%{tag: "ui_code_line", label: nil}, %{text: text, number: number})
       when is_integer(number),
       do: "Line #{number}: #{text}"

  defp label(%{tag: "ui_code_line", label: nil}, %{text: text}), do: text

  defp label(element, attrs) do
    element[:label] || attrs[:accessibility_label] || attrs[:label] || attrs[:title] ||
      filled(attrs[:alt])
  end

  # A title names an element that has no other name and describes one that has, as the
  # native tree does.
  defp description(attrs, label) do
    filled(attrs[:accessibility_description]) ||
      if attrs[:title] != label, do: filled(attrs[:title])
  end

  defp filled(text) when is_binary(text) and text != "", do: text
  defp filled(_text), do: nil

  defp editable(type, disabled, attrs),
    do: if(type in @editable, do: not disabled and flag(attrs[:readonly]) != true)

  # Reported for what can take focus (and anything that has it).
  defp focused(element, type) do
    if "focus" in element.features or type in @editable or element[:focused],
      do: element[:focused] == true
  end

  defp tag_atom(tag) when is_binary(tag) do
    String.to_existing_atom(tag)
  rescue
    ArgumentError -> nil
  end

  defp tag_atom(_tag), do: nil

  # As a click finds it on the screen (`Hob.Window.Shown` has the same rule for `Hob.Test`). Text
  # and boxes without an event are as disabled as what they are in.
  defp disabled?(node, nodes) do
    own_disabled?(node) or
      case node.ancestors do
        [up | _above] -> disabled_with?(node, nodes[up]) and disabled?(nodes[up], nodes)
        [] -> false
      end
  end

  defp own_disabled?(%{type: :ui_button, attrs: %{loading: true}}), do: true

  defp own_disabled?(%{attrs: attrs}),
    do: flag(attrs[:disabled]) == true or flag(attrs[:accessibility_disabled]) == true

  defp disabled_with?(%{type: type, attrs: attrs}, %{type: up}) do
    cond do
      up in List.wrap(@belongs_to[type]) -> true
      type in @controls or up in @holders -> false
      true -> not Enum.any?(attrs, &event?/1)
    end
  end

  defp event?({name, value}), do: value != nil and match?("phx-" <> _, Atom.to_string(name))

  # Rendered attributes carry accessibility state as text ("true", "mixed"), component
  # attributes as booleans.
  defp flag(value) when value in [true, "true"], do: true
  defp flag(value) when value in [false, "false"], do: false
  defp flag(value) when value in [:mixed, "mixed"], do: "mixed"
  defp flag(_absent), do: nil

  defp role(element, attrs, type) do
    explicit = attrs[:accessibility_role] || element[:role]

    cond do
      # One spelling whichever side named it: `list_item` (attribute), `listitem` (native).
      explicit -> explicit |> to_string() |> String.downcase() |> String.replace("_", "")
      # `alt=""`: a decorative image, left out of the accessibility tree.
      type == :img and attrs[:alt] == "" and is_nil(filled(attrs[:label])) -> nil
      # An icon without a label is decoration too.
      type == :ui_icon -> if(filled(attrs[:label]), do: "img")
      role = @tag_roles[type] -> role
      element.tag == "text" -> "text"
      # An element answering clicks without a role reads as the button it acts as.
      "click" in element.features -> "button"
      # By a class, as `<scroll>` does by its tag. A control that scrolls goes by its own name.
      "scroll" in element.features and not String.starts_with?(element.tag, "ui_") -> "scrollable"
      true -> nil
    end
  end

  defp name(element, role, label, content, attrs) do
    cond do
      label not in [nil, ""] -> label
      element[:text] -> element.text
      role in @named_by_content and content != "" -> squish(content)
      attrs[:placeholder] -> attrs[:placeholder]
      true -> nil
    end
  end

  defp squish(text), do: text |> String.split() |> Enum.join(" ")

  # A checkable role reads unchecked when nothing says otherwise (false attributes are
  # left out of the rendered tree).
  defp checked(attrs, role) do
    case flag(attrs[:checked]) || flag(attrs[:accessibility_checked]) do
      nil -> if role in ~w(checkbox switch radio menuitemcheckbox), do: false
      checked -> checked
    end
  end

  defp expanded(%{type: :ui_accordion_item, attrs: attrs, ancestors: [accordion | _]}, nodes),
    do: attrs[:id] in List.wrap(nodes[accordion].attrs[:expanded])

  # A false attribute is left out of the rendered tree.
  defp expanded(%{type: :ui_tree_item, attrs: %{branch: true} = attrs}, _nodes),
    do: flag(attrs[:expanded]) || false

  defp expanded(node, _nodes), do: flag(node.attrs[:accessibility_expanded])

  defp selected(attrs), do: flag(attrs[:selected]) || flag(attrs[:accessibility_selected])

  defp value(_element, :ui_input, %{masked: true}), do: nil
  defp value(_element, :ui_progress, %{indeterminate: true}), do: nil

  defp value(element, _type, attrs) do
    cond do
      is_binary(element[:value]) -> element.value
      Map.has_key?(attrs, :value) -> attrs.value
      Map.has_key?(attrs, :accessibility_value) -> attrs.accessibility_value
      true -> nil
    end
  end

  defp clip([x, y, w, h]), do: {x, y, w, h}
  defp clip(_none), do: nil

  @doc false
  def intersect(nil, _rect), do: nil
  def intersect(_rect, nil), do: nil

  def intersect({x1, y1, w1, h1}, {x2, y2, w2, h2}) do
    left = max(x1, x2)
    top = max(y1, y2)
    right = min(x1 + w1, x2 + w2)
    bottom = min(y1 + h1, y2 + h2)
    if right > left and bottom > top, do: {left, top, right - left, bottom - top}
  end

  @doc """
  The point an action aims at: the centre of what is visible of it. A switch or checkbox
  is laid out as wide as its row but answers only on its toggle and label, which start
  at its left edge, so it is aimed at there.
  """
  def center(%{tag: tag, visible_rect: {x, y, w, h}}) when tag in ~w(ui_switch ui_checkbox),
    do: {x + min(w / 2, h), y + h / 2}

  def center(%{visible_rect: {x, y, w, h}}), do: {x + w / 2, y + h / 2}
  def center(element), do: {element.x + element.width / 2, element.y + element.height / 2}

  @doc "Laid-out elements containing a point, topmost first."
  def stack(model, {x, y}) do
    by_index = Map.new(model.elements, &{&1.index, &1})

    model.elements
    |> Enum.filter(&(within?({x, y}, rect(&1)) and within?({x, y}, &1.clip)))
    |> Enum.sort_by(&stack_order(&1, by_index), :desc)
  end

  # Owned parts (tabs, radio options) are painted inside their owner even though the
  # owner's component bounds are recorded after its children prepaint: put each part
  # above its owner so hit-testing and recording pick the option, not the whole control.
  defp stack_order(%{owner: owner, order: order}, by_index) when is_integer(owner) do
    owner_order =
      case by_index[owner] do
        %{order: o} -> o
        nil -> order
      end

    {max(order, owner_order), 1, order}
  end

  defp stack_order(%{order: order}, _by_index), do: {order, 0, order}

  defp within?({x, y}, {rx, ry, rw, rh}), do: x >= rx and x < rx + rw and y >= ry and y < ry + rh
  defp rect(element), do: {element.x, element.y, element.width, element.height}

  @doc """
  What would take pointer input at `point` instead of `element`: an element drawn over it
  there that handles input and is not inside it, or an open dialog it is not in. Nil when
  the element receives it.
  """
  def covering(model, element, point) do
    above =
      model
      |> stack(point)
      |> Enum.take_while(&(&1.order > element.order))
      |> Enum.find(&(&1.features != [] and not inside?(&1, element) and not inside?(element, &1)))

    cond do
      above ->
        above

      # An open popup menu is drawn over everything, an open dialog too.
      model.dialogs != [] and not in_dialog?(model, element) and
          element[:type] not in [:popup_menu, :popup_menu_item] ->
        dialog = List.last(model.dialogs)

        %{
          tag: "ui_dialog",
          role: "dialog",
          index: dialog,
          name: model.nodes[dialog].attrs[:title],
          id: model.nodes[dialog].attrs[:id]
        }

      true ->
        nil
    end
  end

  @doc "Whether `element` is in the topmost open dialog."
  def in_dialog?(%{dialogs: []}, _element), do: false

  def in_dialog?(%{dialogs: dialogs}, element),
    do: List.last(dialogs) in [element.index | element.ancestors]

  @doc """
  The nearest scrollable area holding `element`: among its ancestors, or by geometry for
  an element the rendered tree doesn't place.
  """
  def scroll_area(model, %{ancestors: []} = element) do
    model.elements
    |> Enum.filter(
      &("scroll" in &1.features and &1.index != element.index and contains?(&1, element))
    )
    |> Enum.min_by(&(&1.width * &1.height), fn -> nil end)
  end

  def scroll_area(model, element) do
    by_index = Map.new(model.elements, &{&1.index, &1})

    Enum.find_value(element.ancestors, &scrolling(by_index[&1]))
  end

  defp scrolling(%{features: features} = area), do: if("scroll" in features, do: area)
  defp scrolling(nil), do: nil

  defp contains?(area, element),
    do:
      element.x >= area.x - 1 and element.x + element.width <= area.x + area.width + 1 and
        (area.height == 0 or element.height <= area.height + 1)
end

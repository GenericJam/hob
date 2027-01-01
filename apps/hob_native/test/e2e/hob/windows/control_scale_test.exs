defmodule Hob.Windows.ControlScaleE2ETest do
  # Each control of `Hob.UI`, in each of its sizes, takes the same place in template points at every
  # UI scale, and so does what comes after it. One with a fixed number of pixels in it doesn't: then
  # fields overlap at a larger text size.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Components.Schema, as: ComponentsSchema
  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Text.Position
  alias Hob.Text.Range, as: TextRange
  alias Hob.Text.RichRun
  alias Hob.UI
  alias Hob.UI.Overlay
  alias Hob.Windows

  @options [{"One", "one"}, {"Two", "two"}]

  defmodule Page do
    @moduledoc "Shows the control it was sent last, and a box after it."
    use Hob.Window

    @impl Hob.Window
    def mount(_args, _session, socket), do: {:ok, Hob.Socket.assign(socket, :control, nil)}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full p-[10px] bg-white">
        {@control}
        <div id="after" class="flex-none w-full h-[10px]"></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:show, control}, socket),
      do: {:noreply, Hob.Socket.assign(socket, :control, control)}

    def handle_info(_event, socket), do: {:noreply, socket}
  end

  test "every control in every size keeps its place at 1, 1.5 and 2", %{windows: windows} do
    shown = for {tag, variant} <- variants(), do: {tag, variant, control(tag, variant)}
    [at_one | larger] = for scale <- [1, 1.5, 2], do: places(windows, scale, shown)

    moved =
      for {scale, at_scale} <- Enum.zip([1.5, 2], larger),
          {{tag, variant, before}, {tag, variant, now}} <- Enum.zip(at_one, at_scale),
          moved <- moved(before, now),
          do: {tag, variant, scale, moved}

    assert moved == []
  end

  defp moved(before, now) do
    names = &Enum.map(&1, fn {name, _place} -> name end)

    if names.(before) == names.(now) do
      for {{name, was}, {name, is}} <- Enum.zip(before, now),
          side <- [:x, :y, :width, :height],
          abs(is[side] - was[side]) > allowed(side, was),
          do: {name, side, was[side], is[side]}
    else
      [{names.(before), names.(now)}]
    end
  end

  # Glyphs are placed on whole pixels, so a text isn't exactly as wide. And the hairlines around a
  # control of the library are one pixel at every scale.
  defp allowed(side, %{width: width}) when side in [:x, :width], do: 2 + width * 0.04
  defp allowed(_side, _was), do: 2

  # Every control has an example below, and each of its sizes, looks and directions is tried.
  defp variants do
    for component <- ComponentsSchema.components(),
        "ui_" <> _name = to_string(component.tag),
        component.tag not in parts(),
        {name, values} <- choices(component),
        value <- values,
        do: {component.tag, %{name => value}}
  end

  # These are only in another one, and its example has them.
  defp parts do
    ~w(ui_popover_trigger ui_popover_content ui_tooltip_trigger ui_dialog_trigger ui_dialog_content
       ui_dropdown_menu_trigger ui_dropdown_menu_item ui_accordion_item ui_virtual_list_item
       ui_virtual_item ui_table_column ui_table_row ui_tree_item ui_code_line ui_sidebar_header
       ui_sidebar_group ui_sidebar_menu ui_sidebar_item ui_status_item)a
  end

  defp choices(component) do
    choices =
      for {name, type} <- component.attrs,
          name in [:size, :variant, :orientation],
          values = enum(type),
          do: {name, values}

    [{:as, ["it is"]} | choices]
  end

  defp enum({:default, type, _default}), do: enum(type)
  defp enum({:enum, values}), do: values
  defp enum(_type), do: nil

  # Where each control and what is in it are, in template points.
  defp places(windows, scale, shown) do
    :ok = Windows.set_ui_scale(windows, scale)
    {:ok, id, pid} = open(windows, :controls, Page, %{})
    _drawn = element(id, "after")

    places =
      for {tag, variant, control} <- shown do
        send(pid, {:show, control})
        {tag, variant, settled(windows, id, scale)}
      end

    :ok = Windows.close(windows, :controls)
    places
  end

  # What opens moves into its place, and a field may take a frame more to measure itself.
  defp settled(windows, id, scale, before \\ nil) do
    %{} = assigns(windows, :controls)
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 30_000)
    {:ok, layout} = Backend.inspect_layout(runtime, id)

    now =
      for element <- layout.elements do
        place = Map.take(element, [:x, :y, :width, :height])
        {element.id || element.tag, Map.new(place, fn {side, at} -> {side, at / scale} end)}
      end

    if now == before, do: now, else: Process.sleep(200) && settled(windows, id, scale, now)
  end

  # ── An example of each ────────────────────────────────────────────────────

  defp control(:ui_input, how), do: with_sizes(&UI.input/1, how, %{value: "Ada"})
  defp control(:ui_checkbox, how), do: with_sizes(&UI.checkbox/1, how, %{checked: true})
  defp control(:ui_switch, how), do: with_sizes(&UI.switch/1, how, %{checked: true})

  defp control(:ui_button, %{size: "icon"} = how),
    do: control(:ui_button, how, %{icon: "trash"})

  defp control(:ui_button, how), do: control(:ui_button, how, %{})

  defp control(:ui_button, how, more),
    do: with_sizes(&UI.button/1, how, Map.merge(%{on_change: nil, on_click: :a}, more))

  defp control(:ui_progress, how),
    do: with_sizes(&UI.progress/1, how, %{on_change: nil, value: 40})

  defp control(:ui_slider, how), do: with_sizes(&UI.slider/1, how, %{value: 40})

  defp control(:ui_select, how),
    do: with_sizes(&UI.select/1, how, %{options: @options, value: "one"})

  defp control(:ui_combobox, how),
    do: with_sizes(&UI.combobox/1, how, %{options: @options, value: "one"})

  defp control(:ui_radio_group, how),
    do: with_sizes(&UI.radio_group/1, how, %{options: @options, value: "one"})

  defp control(:ui_tabs, how),
    do: with_sizes(&UI.tabs/1, how, %{label: nil, options: @options, value: "one"})

  defp control(:ui_accordion, how) do
    item = UI.accordion_item(%{id: "item", title: "More", children: [text("Inside")]})
    with_sizes(&UI.accordion/1, how, %{label: nil, expanded: ["item"], children: [item]})
  end

  defp control(:ui_separator, %{orientation: "vertical"}) do
    ~HOB"""
    <div class="flex h-[40px]"><UI.separator id="it" orientation="vertical" /></div>
    """
  end

  defp control(:ui_separator, _how), do: ~HOB|<UI.separator id="it">Or</UI.separator>|

  defp control(:ui_split, how) do
    assigns = %{orientation: how[:orientation] || "horizontal"}

    ~HOB"""
    <div class="flex-none w-full h-[100px]">
      <UI.split id="it" on_change={:a} orientation={@orientation} sizes={[40, 60]} min_sizes={[20, 20]} max_sizes={[300, 300]}>
        <div id="left" class="w-full h-full"></div>
        <div id="right" class="w-full h-full"></div>
      </UI.split>
    </div>
    """
  end

  defp control(:ui_pan_zoom, _how) do
    ~HOB"""
    <UI.pan_zoom id="it" on_change={:a} label="Page" content_width={100} content_height={50} class="flex-none w-full h-[100px]">
      <div id="page" class="w-full h-full"></div>
    </UI.pan_zoom>
    """
  end

  defp control(:ui_edge_fade, _how) do
    ~HOB"""
    <UI.edge_fade id="it" edges={[:top]} class="flex-none h-[40px]"><text>Under it</text></UI.edge_fade>
    """
  end

  defp control(:ui_frost, _how),
    do: ~HOB|<UI.frost id="it" class="p-4"><text>Frost</text></UI.frost>|

  defp control(:ui_paint, _how) do
    assigns = %{commands: [%{type: :rect, x: 0, y: 0, width: 20, height: 10, color: 0x334155FF}]}
    ~HOB|<UI.paint id="it" commands={@commands} class="flex-none w-full h-[40px]" />|
  end

  defp control(:ui_drop_target, _how) do
    ~HOB|<UI.drop_target id="it" class="p-2" on_drop={:a}><text>Drop here</text></UI.drop_target>|
  end

  defp control(:ui_popover, _how) do
    ~HOB"""
    <Overlay.popover id="it" label="More" open={true} on_change={:a}>
      <:trigger><text>More</text></:trigger>
      <:content><div id="in"><UI.button id="in-button" label="Inside" on_click={:a} /></div></:content>
    </Overlay.popover>
    """
  end

  defp control(:ui_dialog, _how) do
    ~HOB"""
    <Overlay.dialog id="it" title="Title" width={300} open={true} on_change={:a}>
      <:content><div id="in"><UI.input id="in-field" label="Name" value="" on_change={:a} /></div></:content>
    </Overlay.dialog>
    """
  end

  defp control(:ui_dropdown_menu, _how) do
    ~HOB"""
    <Overlay.dropdown_menu id="it" label="Menu" open={true} on_change={:a} on_select={:b}>
      <:trigger><text>Menu</text></:trigger>
      <:item value="one">One</:item>
      <:item value="two">Two</:item>
    </Overlay.dropdown_menu>
    """
  end

  defp control(:ui_tooltip, _how) do
    ~HOB"""
    <Overlay.tooltip id="it">
      <:trigger><text>Point at me</text></:trigger>
      <:content>Help</:content>
    </Overlay.tooltip>
    """
  end

  defp control(:ui_virtual_list, _how) do
    rows = for n <- 1..3, do: UI.virtual_list_item(%{id: "row-#{n}", children: [text("Row")]})
    collection(&UI.virtual_list/1, rows, %{item_height: 24})
  end

  defp control(:ui_virtual_collection, _how) do
    rows = for n <- 1..3, do: UI.virtual_item(%{id: "row-#{n}", children: [text("Row")]})
    collection(&UI.virtual_collection/1, rows, %{})
  end

  defp control(:ui_tree, _how) do
    rows = [
      UI.tree_item(%{
        id: "docs",
        level: 1,
        branch: true,
        expanded: true,
        children: [text("Docs")]
      }),
      UI.tree_item(%{id: "a", level: 2, parent_id: "docs", children: [text("A")]})
    ]

    collection(&UI.tree/1, rows, %{item_height: 24, on_change: :a, on_toggle: :b})
  end

  defp control(:ui_data_table, _how) do
    columns =
      for name <- ["Name", "Size"], do: UI.table_column(%{id: name, label: name, width: 90})

    row = UI.table_row(%{id: "row", children: [text("a.txt"), text("1 KB")]})
    collection(&UI.data_table/1, columns ++ [row], %{})
  end

  defp control(:ui_code_viewer, _how) do
    lines = for n <- 1..3, do: UI.code_line(%{id: "line-#{n}", number: n, text: "defmodule Hob"})
    collection(&UI.code_viewer/1, lines, %{show_line_numbers: true})
  end

  defp control(:ui_rich_text, _how) do
    range = TextRange.new(Position.new(0, 0), Position.new(0, 4))
    runs = [RichRun.new(range, font_weight: :bold)]
    assigns = %{runs: runs}
    ~HOB|<UI.rich_text id="it" label="Text" text="Bold and not" runs={@runs} />|
  end

  defp control(:ui_sidebar, _how) do
    ~HOB"""
    <div class="flex-none w-full h-[200px]">
      <UI.sidebar id="it">
        <UI.sidebar_header id="head"><text>App</text></UI.sidebar_header>
        <UI.sidebar_group id="group" label="Group">
          <UI.sidebar_menu id="menu"><UI.sidebar_item id="item" label="Inbox" on_click={:a} /></UI.sidebar_menu>
        </UI.sidebar_group>
      </UI.sidebar>
    </div>
    """
  end

  defp control(:ui_status_bar, _how) do
    ~HOB"""
    <UI.status_bar id="it">
      <UI.status_item id="one" side="left"><text>Ready</text><text>Now</text></UI.status_item>
    </UI.status_bar>
    """
  end

  defp with_sizes(control, how, attrs) do
    %{id: "it", label: "Label", on_change: :a}
    |> Map.merge(attrs)
    |> Map.merge(Map.delete(how, :as))
    |> Map.reject(fn {_name, value} -> value == nil end)
    |> control.()
  end

  defp collection(control, children, attrs) do
    %{id: "it", label: "Rows", class: "flex-none w-full h-[120px]", children: children}
    |> Map.merge(attrs)
    |> control.()
  end

  defp text(words) do
    assigns = %{words: words}
    ~HOB"<text>{@words}</text>"
  end
end

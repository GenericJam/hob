# Everything that can be disabled, enabled in one window and disabled in the other, and a menu with a
# disabled item, for `os_a11y_atspi_e2e_test.exs`.
defmodule Hob.TestSupport.DisabledControls do
  @moduledoc "All controls, the rows of the lists and the items of a menu, with `:disabled`."
  use Hob.Window

  alias Hob.Text.Buffer
  alias Hob.UI

  @options [%{label: "One", value: "one"}, %{label: "Two", value: "two"}]

  @impl Hob.Window
  def mount(args, socket) do
    {:ok, buffer} = Buffer.new("Text")

    # D-Bus can't carry a zero byte: it is shown as U+FFFD, and must not cost the button its state.
    defaults = %{
      disabled: false,
      open: false,
      label: "Zero " <> <<0>> <> " byte",
      options: @options,
      buffer: buffer
    }

    {:ok, assign(socket, Map.merge(defaults, args))}
  end

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex w-full h-full bg-white">
      <UI.sidebar id="side" collapsible="none" class="w-[160px]">
        <UI.sidebar_group id="group" label="Group">
          <UI.sidebar_menu id="menu">
            <UI.sidebar_item id="item" label="Item" disabled={@disabled} on_click={:item} />
          </UI.sidebar_menu>
        </UI.sidebar_group>
      </UI.sidebar>
      <div class="flex flex-col w-[300px] gap-2 p-2">
        <UI.button id="button" label={@label} disabled={@disabled} on_click={:button} />
        <UI.checkbox id="checkbox" label="Checkbox" checked={false} disabled={@disabled} on_change={:checkbox} />
        <UI.switch id="switch" label="Switch" checked={false} disabled={@disabled} on_change={:switch} />
        <UI.input id="input" label="Input" value="" disabled={@disabled} on_change={:input} />
        <UI.select id="select" label="Select" value="one" options={@options} disabled={@disabled} on_change={:select} />
        <UI.combobox id="combobox" label="Combobox" value="one" options={@options} disabled={@disabled} on_change={:combobox} />
        <UI.radio_group id="radios" label="Radios" value="one" options={@options} disabled={@disabled} on_change={:radios} />
        <UI.tabs id="tabs" value="one" options={@options} disabled={@disabled} on_change={:tabs} />
        <UI.slider id="slider" label="Slider" value={20} min={0} max={100} disabled={@disabled} on_change={:slider} />
        <UI.Overlay.dropdown_menu id="dropdown" label="Dropdown" open={@open} disabled={@disabled} on_change={:dropdown} on_select={:chosen}>
          <:trigger><text>Dropdown</text></:trigger>
          <:item value="one">One</:item>
          <:item value="two" disabled={true}>Two</:item>
        </UI.Overlay.dropdown_menu>
        <text_surface id="surface" buffer={@buffer} disabled={@disabled} class="h-[40px]" on_transaction={:edited} />
      </div>
      <div class="flex flex-col w-[300px] gap-2 p-2">
        <UI.accordion id="accordion" expanded={[]} disabled={@disabled} on_change={:accordion}>
          <UI.accordion_item id="part" title="Part"><text>Inside</text></UI.accordion_item>
        </UI.accordion>
        <UI.virtual_list id="list" label="List" total_count={40} offset={0} item_height={30} disabled={@disabled} on_change={:list} on_range={:range} class="h-[40px]">
          <UI.virtual_list_item id="list-row"><text>List row</text></UI.virtual_list_item>
        </UI.virtual_list>
        <UI.data_table id="table" label="Table" total_count={1} offset={0} item_height={30} header_height={24} disabled={@disabled} on_change={:table} class="h-[70px]">
          <UI.table_column id="name" label="Name" width={200} />
          <UI.table_row id="table-row"><text>Table row</text></UI.table_row>
        </UI.data_table>
        <UI.tree id="tree" label="Tree" total_count={1} offset={0} item_height={30} disabled={@disabled} on_change={:tree} on_toggle={:fold} class="h-[40px]">
          <UI.tree_item id="tree-row" level={1} position={1} set_size={3}><text>Tree row</text></UI.tree_item>
        </UI.tree>
        <UI.code_viewer id="code" label="Code" total_count={500} offset={0} item_height={30} disabled={@disabled} on_change={:code} on_range={:range} class="h-[40px]">
          <UI.code_line id="code-row" text="Code row" />
        </UI.code_viewer>
      </div>
    </div>
    """
  end

  # The list and the code have more rows than are loaded, and ask for them.
  @impl Hob.Window
  def handle_info({:range, :range, _rows}, socket), do: {:noreply, socket}
end

alias Hob.TestSupport.DisabledControls
{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI)

for {name, args} <- [
      {"enabled", %{}},
      {"disabled", %{disabled: true}},
      {"menu", %{open: true}}
    ] do
  {:ok, _id, _pid} =
    Hob.Windows.open(windows, name, DisabledControls, args, title: name, size: {800, 640})
end

# A control that is new, or can be disabled now, has to be in the window too.
source = File.read!(__ENV__.file)

for %{tag: tag, attrs: attrs} <- Hob.Components.Schema.components(), attrs[:disabled] do
  name = tag |> Atom.to_string() |> String.replace_prefix("ui_", "")
  name = if name == "dropdown_menu_item", do: ":item", else: name
  source =~ ~r/<(UI\.)?(Overlay\.)?#{name} / || raise "add #{tag} to #{__ENV__.file}"
end

Process.sleep(:infinity)

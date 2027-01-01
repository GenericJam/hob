# For the tests that compare what hears a click: `test_helpers_test.exs` (a real click, `Hob.Test` and
# the inspector) and `os_a11y_atspi_e2e_test.exs` (the inspector and screen readers).
defmodule Hob.TestSupport.ThingsToClick do
  @moduledoc """
  A window with some things to click, in what `:around` says. `:heard` are the tags of what was
  clicked. `all/0` has every state they can be in.
  """
  use Hob.Window

  alias Hob.Socket

  @all [
    %{around: nil},
    %{around: nil, class: "hidden"},
    %{around: nil, class: "invisible"},
    %{around: nil, disabled: true},
    %{around: nil, loading: true},
    %{around: :group, class: "invisible"},
    %{around: :group, class: "invisible group-hover:visible"},
    %{around: :group, class: "invisible group-hover:bg-red-500"},
    %{around: :folded},
    %{around: :unfolded},
    %{around: :disabled_part},
    %{around: :popover},
    %{around: :closed_popover},
    %{around: :dialog},
    %{around: :closed_dialog},
    %{around: :sidebar},
    %{around: :away},
    %{around: :rows},
    %{around: :rows, disabled: :list},
    %{around: :rows, disabled: :item},
    %{around: :table},
    %{around: :table, disabled: :list},
    %{around: :table, disabled: :item},
    %{around: :tree},
    %{around: :tree, disabled: :list},
    %{around: :tree, disabled: :item},
    %{around: :code},
    %{around: :code, disabled: :list},
    %{around: :code, disabled: :item}
  ]

  @doc "The arguments of every window."
  def all, do: @all

  @doc "The IDs of what can be clicked in a window with these arguments, by tag."
  def targets(%{around: around}) when around in [:rows, :table, :tree],
    do: [row: "target-row", button: "target-button"]

  def targets(%{around: :code}), do: [row: "target-row"]

  def targets(_args) do
    [
      button: "target-button",
      div: "target-div",
      checkbox: "target-checkbox",
      in: "target-in"
    ]
  end

  @impl Hob.Window
  def mount(args, _session, socket),
    do:
      {:ok,
       Socket.assign(
         socket,
         Map.merge(%{class: "", disabled: false, loading: false, heard: []}, args)
       )}

  @impl Hob.Window
  def render(%{around: around} = assigns) when around in [:rows, :table, :tree, :code] do
    ~HOB"""
    <div class="flex flex-col w-full h-full bg-white">
      <Hob.UI.data_table :if={@around == :table} id="table" label="Table" item_height={120} header_height={24} total_count={1} offset={0} class="h-[260px] shrink-0" on_change={:row} disabled={@disabled == :list}>
        <Hob.UI.table_column id="name" label="Name" width={400} />
        <Hob.UI.table_row id="target-row" disabled={@disabled == :item}>
          <Hob.UI.button id="target-button" label="Button" on_click={:button} />
        </Hob.UI.table_row>
      </Hob.UI.data_table>
      <Hob.UI.tree :if={@around == :tree} id="tree" label="Tree" item_height={120} total_count={1} offset={0} class="h-[260px] shrink-0" on_change={:row} on_toggle={:fold} disabled={@disabled == :list}>
        <Hob.UI.tree_item id="target-row" level={1} disabled={@disabled == :item}>
          <Hob.UI.button id="target-button" label="Button" on_click={:button} />
        </Hob.UI.tree_item>
      </Hob.UI.tree>
      <Hob.UI.code_viewer :if={@around == :code} id="code" label="Code" item_height={120} total_count={1} offset={0} class="h-[120px] shrink-0" on_change={:row} disabled={@disabled == :list}>
    <Hob.UI.code_line id="target-row" text="Line" disabled={@disabled == :item} />
    </Hob.UI.code_viewer>
      <Hob.UI.virtual_list :if={@around == :rows} id="rows" label="Rows" item_height={120} class="h-[260px] shrink-0" on_change={:row} disabled={@disabled == :list}>
        <Hob.UI.virtual_list_item id="target-row" disabled={@disabled == :item}>
          <Hob.UI.button id="target-button" label="Button" on_click={:button} />
        </Hob.UI.virtual_list_item>
      </Hob.UI.virtual_list>
    </div>
    """
  end

  def render(assigns) do
    assigns = Map.put(assigns, :things, things(assigns))

    ~HOB"""
    <div class="flex flex-col w-full h-full bg-white">
      <div :if={@around == nil} class="flex flex-col">{@things}</div>
      <div :if={@around == :group} class="flex flex-col group"><div class={["flex flex-col", @class]}>{@things}</div></div>
      <Hob.UI.accordion :if={@around in [:folded, :unfolded, :disabled_part]} id="parts" disabled={@around == :disabled_part} expanded={if @around == :folded, do: [], else: ["part"]} on_change={:parts}>
        <Hob.UI.accordion_item id="part" title="Part">{@things}</Hob.UI.accordion_item>
      </Hob.UI.accordion>
      <Hob.UI.Overlay.popover :if={@around in [:popover, :closed_popover]} id="more" label="More" open={@around == :popover} on_change={:more}>
        <:trigger><text>More</text></:trigger>
        <:content>{@things}</:content>
      </Hob.UI.Overlay.popover>
      <Hob.UI.Overlay.dialog :if={@around in [:dialog, :closed_dialog]} id="sure" title="Sure?" open={@around == :dialog} on_change={:sure}>
        <:content>{@things}</:content>
      </Hob.UI.Overlay.dialog>
      <Hob.UI.sidebar :if={@around in [:sidebar, :away]} id="side" collapsible="offcanvas" collapsed={@around == :away}>
        <Hob.UI.sidebar_header id="head">{@things}</Hob.UI.sidebar_header>
      </Hob.UI.sidebar>
    </div>
    """
  end

  defp things(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-1 w-40">
      <Hob.UI.button id="target-button" label="Button" disabled={@disabled} loading={@loading} on_click={:button} />
      <div id="target-div" class="w-20 h-6 bg-red-500" on_click={:div}></div>
      <Hob.UI.checkbox id="target-checkbox" label="Box" checked={false} disabled={@disabled} on_change={:checkbox} />
      <div class={["w-20 h-6", @around == nil && @class]}><div id="target-in" class="visible w-20 h-6 bg-blue-500" on_click={:in}></div></div>
    </div>
    """
  end

  @impl Hob.Window
  def handle_info({_kind, tag, _value}, socket),
    do: {:noreply, Socket.update(socket, :heard, &[tag | &1])}
end

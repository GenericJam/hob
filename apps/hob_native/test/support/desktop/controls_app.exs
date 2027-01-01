# A button directly in everything that can hold one, for the tests that start it in its own OS
# process.

defmodule Hob.TestSupport.ControlsApp.View do
  use Hob.View

  alias Hob.UI

  @impl Hob.View
  def render(assigns) do
    ~HOB"""
    <div class="flex w-full h-full gap-3 p-4 bg-white text-slate-900">
      <div class="flex flex-col w-[320px] gap-3">
        <text id="pressed">{"Pressed: " <> @pressed}</text>
        <UI.virtual_list id="list" label="List" item_height={40} phx-change="selected" class="h-[48px]">
          <UI.virtual_list_item id="list-row"><UI.button id="in-list" label="In a list" phx-click="in-list" /></UI.virtual_list_item>
        </UI.virtual_list>
        <UI.data_table id="table" label="Table" total_count={1} offset={0} item_height={40} header_height={24} phx-change="selected" class="h-[80px]">
          <UI.table_column id="name" label="Name" width={300} />
          <UI.table_row id="table-row"><UI.button id="in-table" label="In a table" phx-click="in-table" /></UI.table_row>
        </UI.data_table>
        <UI.tree id="tree" label="Tree" total_count={1} offset={0} item_height={40} phx-change="selected" phx-toggle="toggled" class="h-[48px]">
          <UI.tree_item id="tree-row" level={1}><UI.button id="in-tree" label="In a tree" phx-click="in-tree" /></UI.tree_item>
        </UI.tree>
        <UI.virtual_collection id="collection" label="Collection" class="h-[48px]">
          <UI.virtual_item id="collection-row"><UI.button id="in-collection" label="In a collection" phx-click="in-collection" /></UI.virtual_item>
        </UI.virtual_collection>
      </div>
      <div class="flex flex-col w-[320px] gap-3">
        <UI.accordion id="accordion" expanded={["part"]} phx-change="expanded">
          <UI.accordion_item id="part" title="Part"><UI.button id="in-accordion" label="In an accordion" phx-click="in-accordion" /></UI.accordion_item>
        </UI.accordion>
        <UI.drop_target id="drop" phx-drop="dropped"><UI.button id="in-drop" label="In a drop target" phx-click="in-drop" /></UI.drop_target>
        <UI.edge_fade id="fade"><UI.button id="in-fade" label="In a fade" phx-click="in-fade" /></UI.edge_fade>
        <UI.frost id="frost"><UI.button id="in-frost" label="In a frost" phx-click="in-frost" /></UI.frost>
        <UI.status_bar id="status">
          <UI.status_item id="status-left" side="left"><UI.button id="in-status" label="In a status bar" phx-click="in-status" /></UI.status_item>
        </UI.status_bar>
      </div>
    </div>
    """
  end

  @impl Hob.View
  def handle_event("in-" <> _place = pressed, _event, assigns),
    do: {:noreply, %{assigns | pressed: pressed}}

  def handle_event(_event, _payload, assigns), do: {:noreply, assigns}
end

defmodule Hob.TestSupport.ControlsApp do
  use Hob.Application

  @impl Hob.Application
  def mount(_args) do
    {:ok,
     [
       window "Controls" do
         size(720, 480)
         root(Hob.TestSupport.ControlsApp.View, pressed: "")
       end
     ]}
  end
end

{:ok, _supervisor} =
  Supervisor.start_link([Hob.TestSupport.ControlsApp], strategy: :one_for_one)

Process.sleep(:infinity)

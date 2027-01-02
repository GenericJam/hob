defmodule Hob.Native.InspectorVirtualListsE2ETest do
  # The inspector on lists that render only the items in view (#63): each drawn item and
  # everything in it stands at its own tree position, with its own id, and an item far
  # out of view is scrolled to until its list draws it.
  use ExUnit.Case, async: false

  alias Hob.Inspector
  alias Hob.TestSupport.Desktop

  import Hob.TestSupport.Desktop, only: [start_runtime!: 2]

  @moduletag :e2e
  @moduletag timeout: 90_000

  setup context do
    endpoint =
      Path.join(System.tmp_dir!(), "hob-virtual-#{System.unique_integer([:positive])}.json")

    System.put_env("HOB_INSPECT_FILE", endpoint)
    Application.put_env(:hob, :inspect, true)

    on_exit(fn ->
      Application.delete_env(:hob, :inspect)
      System.delete_env("HOB_INSPECT_FILE")
      File.rm(endpoint)
    end)

    Desktop.setup(context, [])
  end

  defmodule ListsView do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex gap-3 w-full h-full p-3 bg-slate-950 text-white">
        <div class="flex flex-col w-[240px] h-full gap-2">
          <text id="picked">Picked: {assigns.picked || "none"}</text>
          <text id="opened">Opened: {assigns.opened || "none"}</text>
          <UI.virtual_collection id="messages" label="Messages" overdraw={40} class="h-[400px] bg-slate-900">
            {Enum.map(1..60, &message/1)}
          </UI.virtual_collection>
        </div>
        <UI.virtual_list
          id="rows"
          label="Rows"
          selected={assigns.picked}
          item_height={32}
          phx-change="picked"
          class="w-[200px] h-[400px] bg-slate-900"
        >
          {Enum.map(1..200, &row/1)}
        </UI.virtual_list>
        <UI.data_table id="records" label="Records" item_height={32} class="w-[260px] h-[400px]">
          <UI.table_column id="name" label="Name" width={200} />
          <UI.table_column id="size" label="Size" width={160} />
          {Enum.map(1..80, &record/1)}
        </UI.data_table>
      </div>
      """
    end

    @impl Hob.View
    def handle_event("picked", %{value: id}, assigns), do: {:noreply, %{assigns | picked: id}}
    def handle_event("flagged", _event, assigns), do: {:noreply, assigns}
    def handle_event("opened", _event, assigns), do: {:noreply, %{assigns | opened: "msg-55"}}

    # Message 2 has a control without a name: an accessibility finding inside an item.
    # Message 55 has one named by its text, far out of view at first.
    defp message(n) do
      assigns = %{n: n}

      ~HOB"""
      <UI.virtual_item id={"msg-#{assigns.n}"}>
        <div class="flex items-center gap-2 h-[48px] px-3 border-b border-slate-700">
          <text>Message {assigns.n}</text>
          <div :if={assigns.n == 2} id="msg-2-flag" class="w-[16px] h-[16px] bg-amber-400" phx-click="flagged"></div>
          <div :if={assigns.n == 55} class="px-2 bg-slate-700" phx-click="opened"><text>Open {assigns.n}</text></div>
        </div>
      </UI.virtual_item>
      """
    end

    defp row(n) do
      assigns = %{n: n}

      ~HOB"""
      <UI.virtual_list_item id={"row-#{assigns.n}"}>
        <div class="flex items-center h-[32px] px-3"><text>Row {assigns.n}</text></div>
      </UI.virtual_list_item>
      """
    end

    defp record(n), do: UI.table_row(%{id: "rec-#{n}", children: ["record-#{n}", "#{n} KB"]})
  end

  defmodule ListsApp do
    use Hob.Application

    @impl Hob.Application
    def mount(_args) do
      {:ok,
       [
         window "Hob Inspector Virtual Lists E2E #{System.unique_integer([:positive])}" do
           size(760, 440)
           root(ListsView, picked: nil, opened: nil)
         end
       ]}
    end
  end

  defmodule LinesView do
    @moduledoc false
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex gap-3 w-full h-full p-3">
        <UI.code_viewer id="code" label="Code" total_count={500} offset={0} item_height={24} class="w-[300px] h-[200px]">
          <UI.code_line :for={n <- 1..500} id={"line-#{n}"} number={n} text={"line #{n}"} />
        </UI.code_viewer>
        <UI.tree id="files" label="Files" item_height={24} phx-change="picked" phx-toggle="picked" class="w-[200px] h-[200px]">
          <UI.tree_item id="lib" position={1} set_size={2} branch expanded>lib</UI.tree_item>
          <UI.tree_item id="a" parent_id="lib" level={2} position={1} set_size={1}>a.ex</UI.tree_item>
          <UI.tree_item id="test" position={2} set_size={2}>test</UI.tree_item>
        </UI.tree>
      </div>
      """
    end

    @impl Hob.View
    def handle_event("picked", _event, assigns), do: {:noreply, assigns}
  end

  defmodule LinesApp do
    @moduledoc false
    use Hob.Application

    @impl Hob.Application
    def mount(_args) do
      {:ok,
       [
         window "Hob Inspector Lines E2E #{System.unique_integer([:positive])}" do
           size(560, 240)
           root(LinesView, [])
         end
       ]}
    end
  end

  # What VoiceOver says after an item: "3 of 60". Only the items that are drawn are in the tree.
  @tag skip: not match?({:unix, :darwin}, :os.type()) && "NSAccessibility: macOS only"
  test "an item says which it is of all there are, drawn or not", %{desktop: desktop} do
    runtime = start_runtime!(desktop, app: ListsApp)
    Inspector.settle(runtime)
    assert %{"Message 1" => {1, 60}, "Row 1" => {1, 200}, "Row 3" => {3, 200}} = places(runtime)

    Inspector.scroll_to(runtime, "msg-50")
    Inspector.scroll_to(runtime, "row-150")
    Inspector.settle(runtime)
    assert %{"Message 50" => {50, 60}, "Row 150" => {150, 200}} = places(runtime)

    # Lines are counted in the whole file, a tree's items among those beside them.
    runtime = start_runtime!(desktop, app: LinesApp)
    Inspector.settle(runtime)

    assert %{"Line 2: line 2" => {2, 500}, "lib" => {1, 2}, "a.ex" => {1, 1}, "test" => {2, 2}} =
             places(runtime)
  end

  defp places(runtime) do
    for %{name: name, native: %{ax_position_in_set: position, ax_size_of_set: size}} <-
          flatten(Inspector.os_a11y(runtime, format: :tree).nodes),
        into: %{},
        do: {name, {position, size}}
  end

  defp flatten(nodes), do: Enum.flat_map(nodes, &[&1 | flatten(&1[:children] || [])])

  test "virtualised lists: their own positions and ids, found, clicked, scrolled, revealed",
       %{desktop: desktop} do
    runtime = start_runtime!(desktop, app: ListsApp)
    Inspector.settle(runtime)

    # One element per tree position, each id on the element the tree gives it to.
    %{elements: elements} = Inspector.layout(runtime)
    indexes = Enum.map(elements, & &1.index)
    assert indexes == Enum.uniq(indexes)

    tags = for %{id: id, tag: tag} <- elements, do: {id |> String.split("-") |> hd(), tag}

    assert Enum.sort(Enum.uniq(tags)) == [
             {"messages", "ui_virtual_collection"},
             {"msg", "div"},
             {"msg", "ui_virtual_item"},
             {"opened", "text"},
             {"picked", "text"},
             {"rec", "ui_table_row"},
             {"records", "ui_data_table"},
             {"row", "ui_virtual_list_item"},
             {"rows", "ui_virtual_list"}
           ]

    assert [%{id: "msg-3", role: "listitem", visible: true}] =
             Inspector.find(runtime, role: "listitem", name: "Message 3", exact: true)

    assert [%{id: "row-2", visible: true}] =
             Inspector.find(runtime, role: "option", name: "Row 2", exact: true)

    # Items far out of view aren't drawn, so not laid out.
    assert Inspector.find(runtime, test_id: "msg-50") == []

    snapshot = Inspector.aria_snapshot(runtime).snapshot
    assert snapshot =~ ~s(- list "Messages" #messages:\n  - listitem "Message 1" #msg-1\n)
    assert snapshot =~ ~s(- listbox "Rows" #rows:\n  - option "Row 1" #row-1\n)
    assert snapshot =~ ~s(- grid "Records" #records:\n  - row "record-1 1 KB" #rec-1\n)

    # The accessibility audit sees inside the drawn items.
    %{findings: findings} = Inspector.a11y_audit(runtime, rules: ["name"], pixels: false)
    assert Enum.any?(findings, &match?(%{rule: "name", element: %{id: "msg-2-flag"}}, &1))

    # A click on an item drawn, and on one far out of view: its list scrolls to it first,
    # the same item as it scrolls whether named by its text, its role and name, or its
    # place among the items (`nth` counts the items drawn or not).
    rows_nth = &[role: "option", within: "rows", nth: &1]
    # Not drawn yet: `find` has nothing to show for it.
    assert Inspector.find(runtime, rows_nth.(150)) == []
    Inspector.click(runtime, rows_nth.(150))
    assert %{pass: true} = Inspector.expect(runtime, "picked", text: "Picked: row-151")
    # `find` and `wait_for` take the item the action took, now drawn; the first item,
    # scrolled out of view, isn't.
    assert [%{id: "row-151"}] = Inspector.find(runtime, rows_nth.(150))
    assert %{found: [%{id: "row-151"}]} = Inspector.wait_for(runtime, rows_nth.(150))
    assert Inspector.find(runtime, rows_nth.(0)) == []
    Inspector.click(runtime, role: "button", name: "Open 55", exact: true)
    assert %{pass: true} = Inspector.expect(runtime, "opened", text: "Opened: msg-55")
    Inspector.click(runtime, "row-4")
    assert %{pass: true} = Inspector.expect(runtime, "picked", text: "Picked: row-4")
    Inspector.click(runtime, text: "Row 150", exact: true)
    assert %{pass: true} = Inspector.expect(runtime, "picked", text: "Picked: row-150")
    assert [%{visible: true}] = Inspector.find(runtime, test_id: "row-150")

    assert %{visible: true, scrolled: %{target: ~s(list "Messages" #messages), offset: [_, at]}} =
             Inspector.scroll_to(runtime, "msg-50")

    assert at > 0
    assert Inspector.aria_snapshot(runtime).snapshot =~ ~s(  - listitem "Message 50" #msg-50\n)

    assert %{visible: true, scrolled: %{target: ~s(grid "Records" #records)}} =
             Inspector.scroll_to(runtime, text: "record-70", exact: true)

    # The wheel over a list reports where it took it.
    assert %{scrolled: %{target: ~s(list "Messages" #messages), moved: [_, -100.0]}} =
             Inspector.scroll(runtime, "messages", {0, -100})

    assert %{scrolled: %{target: ~s(listbox "Rows" #rows), moved: [_, moved]}} =
             Inspector.scroll(runtime, "rows", {0, -64})

    assert moved == -64.0

    # A data table scrolls its columns sideways too.
    assert %{scrolled: %{target: ~s(grid "Records" #records), moved: [100.0, down]}} =
             Inspector.scroll(runtime, "records", {100, 0})

    assert down == 0
  end
end

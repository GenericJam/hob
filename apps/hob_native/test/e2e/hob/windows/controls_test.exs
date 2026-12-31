defmodule Hob.Windows.ControlsE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Text.Position
  alias Hob.Text.Range, as: TextRange
  alias Hob.Text.RichRun
  alias Hob.UI
  alias Hob.UI.Overlay

  # Binary, so that a tag which only survives as text shows.
  @tag_of_row {:row, <<255, 0>>}
  @count 100_000

  @tag x11()
  test "a field: the edits, Enter with the text, and the focus", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="flex flex-col gap-4 p-4 bg-white">
        <UI.input
          id="name"
          label="Name"
          value={assigns.name}
          on_change={{:name, :edit}}
          on_submit={{:name, :send}}
          on_focus={{:name, :in}}
          on_blur={{:name, :out}}
        />
        <text_input id="other" value="" on_change={:other} on_focus={:other_in} />
      </div>
      """
    end

    live =
      live(windows, %{name: ""}, view, fn
        {:change, {:name, :edit}, text}, _assigns -> %{name: text}
        _event, _assigns -> %{}
      end)

    click(live, "name")
    assert_receive {:told, {:focus, {:name, :in}, info}}, 30_000
    assert info == %{}

    keys(live, ["a", "b", "Return"])
    assert_receive {:told, {:change, {:name, :edit}, "a"}}, 30_000
    assert_receive {:told, {:change, {:name, :edit}, "ab"}}, 30_000
    assert_receive {:told, {:submit, {:name, :send}, "ab"}}, 30_000

    click(live, "other")
    assert_receive {:told, {:blur, {:name, :out}, %{}}}, 30_000
    assert_receive {:told, {:focus, :other_in, %{}}}, 30_000
  end

  @tag x11()
  test "a tree: a branch unfolds, and a row is chosen and opened", %{windows: windows} do
    view = fn assigns ->
      ids = if assigns.unfolded, do: ["docs", "a.txt"], else: ["docs"]

      items =
        for {id, at} <- Enum.with_index(ids) do
          UI.tree_item(%{
            id: id,
            level: at + 1,
            parent_id: if(at == 1, do: "docs"),
            branch: at == 0,
            expanded: at == 0 and assigns.unfolded,
            children: [~HOB"<text>{id}</text>"]
          })
        end

      ~HOB"""
      <div class="w-full h-full bg-white">
        <UI.tree
          id="files"
          label="Files"
          selected={assigns.selected}
          item_height={40}
          on_change={{:pick, 1}}
          on_toggle={{:fold, 2}}
          on_activate={{:open, 3}}
          class="h-[200px]"
        >
          {items}
        </UI.tree>
      </div>
      """
    end

    live =
      live(windows, %{selected: nil, unfolded: false}, view, fn
        {:change, {:pick, 1}, id}, _assigns -> %{selected: id}
        {:toggle, {:fold, 2}, "docs"}, assigns -> %{unfolded: not assigns.unfolded}
        _event, _assigns -> %{}
      end)

    click(live, "files", {150, 20})
    assert_receive {:told, {:change, {:pick, 1}, "docs"}}, 30_000

    keys(live, "Right")
    assert_receive {:told, {:toggle, {:fold, 2}, "docs"}}, 30_000

    keys(live, "Down")
    assert_receive {:told, {:change, {:pick, 1}, "a.txt"}}, 30_000

    keys(live, "Return")
    assert_receive {:told, {:activate, {:open, 3}, "a.txt"}}, 30_000

    click(live, "files", {150, 60}, 2)
    assert_receive {:told, {:activate, {:open, 3}, "a.txt"}}, 30_000
    assert %{selected: "a.txt", unfolded: true} = assigns(windows, :live)
  end

  @tag x11()
  test "a dropdown menu: it opens, and an item is chosen", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="p-4 w-full h-full bg-white">
        <Overlay.dropdown_menu
          id="more"
          label="More"
          open={assigns.open}
          on_change={:menu}
          on_select={{:do, assigns.tag}}
        >
          <:trigger><button id="trigger"><text>More</text></button></:trigger>
          <:item value="copy">Copy</:item>
          <:item value="gone" disabled={true}>Gone</:item>
          <:item value="delete">Delete</:item>
        </Overlay.dropdown_menu>
      </div>
      """
    end

    live =
      live(windows, %{open: false, tag: @tag_of_row}, view, fn
        {:change, :menu, open}, _assigns -> %{open: open}
        _event, _assigns -> %{}
      end)

    click(live, "trigger")
    assert_receive {:told, {:change, :menu, true}}, 30_000

    keys(live, ["Down", "Down", "Return"])
    assert_receive {:told, {:select, {:do, @tag_of_row}, "delete"}}, 30_000
    assert_receive {:told, {:change, :menu, false}}, 30_000
    assert assigns(windows, :live).open == false
  end

  @tag x11()
  test "a table: a column sorts, a cell is chosen, and rows load as it scrolls",
       %{windows: windows} do
    view = fn assigns ->
      columns =
        for id <- ["name", "size"],
            do: UI.table_column(%{id: id, label: id, width: 150, sortable: id == "name"})

      rows =
        for n <- rows(assigns.range),
            do: UI.table_row(%{id: "row-#{n}", children: [cell("name #{n}"), cell("#{n}")]})

      ~HOB"""
      <div class="w-full h-full bg-white">
        <UI.data_table
          id="table"
          label="Files"
          total_count={100_000}
          offset={assigns.range.first}
          item_height={40}
          header_height={40}
          sort_column={if assigns.sorted, do: "name"}
          sort_direction={if assigns.sorted, do: "ascending", else: "none"}
          on_change={:row}
          on_cell_change={:cell}
          on_sort={:sort}
          on_range={:load}
          class="h-[280px]"
        >
          {columns ++ rows}
        </UI.data_table>
      </div>
      """
    end

    live =
      live(windows, %{range: %{first: 0, last: 0}, sorted: false}, view, fn
        {:range, :load, range}, _assigns -> %{range: range}
        {:sort, :sort, "name"}, _assigns -> %{sorted: true}
        _event, _assigns -> %{}
      end)

    assert_receive {:told, {:range, :load, %{first: 0, last: last}}}, 30_000
    assert last in 6..40

    # The table's place is that of its rows. Its head is above them.
    click(live, "table", {40, -20})
    assert_receive {:told, {:sort, :sort, "name"}}, 30_000
    assert assigns(windows, :live).sorted

    click(live, "table", {200, 60})
    assert_receive {:told, {:change, :row, "row-1"}}, 30_000
    assert_receive {:told, {:cell_change, :cell, ["row-1", "size"]}}, 30_000

    wheel(live, "table", -4_000)
    assert %{first: first} = range_after(20)
    assert first > 20
  end

  @tag x11()
  test "a list of 100,000 rows loads those it shows, wherever it is", %{windows: windows} do
    view = fn assigns ->
      items =
        for n <- rows(assigns.range),
            do: UI.virtual_list_item(%{id: "row-#{n}", children: [cell("row #{n}")]})

      ~HOB"""
      <div class="w-full h-full bg-white">
        <UI.virtual_list
          id="list"
          label="Rows"
          total_count={100_000}
          offset={assigns.range.first}
          reveal={assigns.reveal && "row-#{assigns.reveal}"}
          reveal_index={assigns.reveal}
          item_height={40}
          on_range={{:load, assigns.folder}}
          on_change={:jump}
          class="h-[280px]"
        >
          {items}
        </UI.virtual_list>
      </div>
      """
    end

    state = %{range: %{first: 0, last: 0}, reveal: nil, folder: <<"caf", 233>>}

    live =
      live(windows, state, view, fn
        {:range, {:load, _folder}, range}, _assigns -> %{range: range}
        {:change, :jump, _id}, _assigns -> %{reveal: @count - 1}
      end)

    assert_receive {:told, {:range, {:load, <<"caf", 233>>}, %{first: 0, last: last} = range}},
                   30_000

    assert last in 7..40
    # Two numbers, not the rows between them.
    assert map_size(range) == 2

    click(live, "list", {100, 20})
    assert_receive {:told, {:change, :jump, "row-0"}}, 30_000
    assert %{first: first, last: @count} = range_after(@count - 40)
    assert first > @count - 40

    drawn(windows, live.id)
    assert %{range: %{last: @count}} = assigns(windows, :live)
  end

  @tag x11()
  test "a collection of rows with heights of their own says which are seen", %{windows: windows} do
    view = fn _assigns ->
      items =
        for n <- 0..99, do: UI.virtual_item(%{id: "item-#{n}", children: [cell("item #{n}")]})

      ~HOB"""
      <div class="w-full h-full bg-white">
        <UI.virtual_collection id="talk" label="Talk" on_range={:seen} class="h-[200px]">
          {items}
        </UI.virtual_collection>
      </div>
      """
    end

    live = live(windows, %{}, view)
    assert_receive {:told, {:range, :seen, %{first: 0, last: last}}}, 30_000
    assert last in 2..99
    wheel(live, "talk", -800)
    assert %{first: first} = range_after(2)
    assert first >= 2
  end

  @tag x11()
  test "rich text: a link", %{windows: windows} do
    runs = [
      RichRun.new(TextRange.new(Position.new(0, 0), Position.new(0, 12)), link: "note://1")
    ]

    view = fn assigns ->
      ~HOB"""
      <div id="page" class="w-full h-full bg-white">
        <UI.rich_text
          id="text"
          label="Text"
          text="Open details and more"
          runs={assigns.runs}
          on_link={{:follow, nil}}
        />
      </div>
      """
    end

    live = live(windows, %{runs: runs}, view)
    click(live, "page", {20, 10})
    assert_receive {:told, {:link, {:follow, nil}, "note://1"}}, 30_000
  end

  @tag x11()
  test "a combobox: what is searched for, and what is chosen", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="p-4 w-full h-full bg-white">
        <UI.combobox
          id="city"
          label="City"
          value={assigns.city}
          options={["Oslo", "Paris"]}
          on_change={:city}
          on_search={{:find, :city}}
        />
      </div>
      """
    end

    live =
      live(windows, %{city: nil}, view, fn
        {:change, :city, city}, _assigns -> %{city: city}
        _event, _assigns -> %{}
      end)

    click(live, "city")
    keys(live, ["p", "a"])
    assert_receive {:told, {:search, {:find, :city}, "pa"}}, 30_000
    keys(live, "Return")
    assert_receive {:told, {:change, :city, "Paris"}}, 30_000
  end

  @tag x11()
  test "a slider: its changes, and once that it was let go", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="p-4 w-full h-full bg-white">
        <UI.slider
          id="volume"
          label="Volume"
          value={assigns.volume}
          on_change={:volume}
          on_release={{:volume, :done}}
        />
      </div>
      """
    end

    live =
      live(windows, %{volume: 0}, view, fn
        {:change, :volume, volume}, _assigns -> %{volume: volume}
        _event, _assigns -> %{}
      end)

    click(live, "volume")
    assert_receive {:told, {:release, {:volume, :done}, volume}}, 30_000
    assert volume > 20 and volume < 80
    assert_received {:told, {:change, :volume, ^volume}}
    refute_received {:told, {:release, _tag, _volume}}
  end

  @tag x11()
  test "a dialog: Enter confirms, Escape asks to close", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div class="p-4 w-full h-full bg-white">
        <Overlay.dialog
          id="sure"
          title="Sure?"
          width={300}
          open={assigns.open}
          on_change={:sure}
          on_confirm={{:delete, 7}}
        >
          <:trigger><button id="ask"><text>Delete</text></button></:trigger>
          <:content><text>It can't be undone</text></:content>
        </Overlay.dialog>
      </div>
      """
    end

    live =
      live(windows, %{open: false}, view, fn
        {:change, :sure, open}, _assigns -> %{open: open}
        _event, _assigns -> %{}
      end)

    click(live, "ask")
    assert_receive {:told, {:change, :sure, true}}, 30_000
    keys(live, "Return")
    assert_receive {:told, {:confirm, {:delete, 7}, info}}, 30_000
    assert info == %{}
    keys(live, "Escape")
    assert_receive {:told, {:change, :sure, false}}, 30_000
  end

  # The first range that starts at `first` or after it.
  defp range_after(first) do
    receive do
      {:told, {:range, _tag, %{first: at} = range}} when at >= first -> range
      {:told, {:range, _tag, _earlier}} -> range_after(first)
    after
      30_000 -> flunk("no range from #{first} on")
    end
  end

  defp rows(%{first: first, last: last}), do: Enum.to_list(first..(last - 1)//1)

  defp cell(text), do: %Hob.Element{type: :text, children: [text]}
end

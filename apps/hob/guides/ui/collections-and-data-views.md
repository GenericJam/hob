# Collections and data views

Hob provides variable-height and uniform source-backed collection primitives.
Stable identities and explicit bounds let native displays virtualize layout
without moving application data policy out of Elixir.

## A window with a list

```elixir
defmodule MyApp.ChatWindow do
  use Hob.Window, title: "Chat", size: {420, 480}

  import Hob.UI

  @impl true
  def mount(_args, socket) do
    messages = [%{id: 1, text: "Hello"}]

    {:ok,
     assign(socket, messages: messages, draft: "", next_id: 2, follow_request: 0, above: 0)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col w-full h-full gap-2 p-4">
      <.virtual_collection
        id="messages"
        label="Conversation"
        alignment="bottom"
        follow="tail"
        follow_request={@follow_request}
        on_range={:in_sight}
        class="h-[360px]"
      >
        <.virtual_item :for={message <- @messages} id={message.id} revision={0}>
          <text class="p-2">{message.text}</text>
        </.virtual_item>
      </.virtual_collection>
      <.input id="draft" label="Message" value={@draft} on_change={:draft} on_submit={:send} />
      <text class="text-sm text-muted-foreground">
        {length(@messages)} messages, {@above} of them above
      </text>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :draft, draft}, socket), do: {:noreply, assign(socket, draft: draft)}

  def handle_info({:range, :in_sight, %{first: first}}, socket),
    do: {:noreply, assign(socket, above: first)}

  def handle_info({:submit, :send, ""}, socket), do: {:noreply, socket}

  def handle_info({:submit, :send, text}, socket) do
    %{messages: messages, next_id: id, follow_request: request} = socket.assigns
    messages = messages ++ [%{id: id, text: text}]

    {:noreply,
     assign(socket, messages: messages, draft: "", next_id: id + 1, follow_request: request + 1)}
  end
end
```

Only the messages in sight are drawn, but all of them are in every tree the window renders. For many
thousands take a [source-backed list](#source-backed-lists). `on_range` tells which are in sight, so at
`first: 0` a chat can load older ones. A new `follow_request` brings the reader to the end.

To open it: `Hob.Windows.open(windows, :chat, MyApp.ChatWindow)`, as in
[Your first application](first-application.html#a-window).

## Virtualized collections

`virtual_collection/1` is the variable-height primitive for transcripts,
activity feeds, and other heterogeneous collections. The complete logical
collection stays in the renderer-independent snapshot, while the native display
measures and renders the visible region with bounded pixel `overdraw`.

```elixir
<UI.virtual_collection
  id="transcript"
  label="Conversation"
  alignment="bottom"
  follow="tail"
  follow_request={@follow_request}
  overdraw={320}
  on_range={:messages_visible}
  class="h-[560px]"
>
  {Enum.map(@messages, fn message ->
    UI.virtual_item(%{
      id: message.id,
      revision: message.revision,
      children: [render_message(message)]
    })
  end)}
</UI.virtual_collection>
```

`alignment="bottom"` starts short collections at the lower edge. `follow="tail"`
tracks appended or growing tail content until the user scrolls away; increment
`follow_request` to explicitly return to the tail. To reveal a retained item,
set `reveal` and increment `reveal_request`. The truthful placement strategies
for the variable-height primitive are `nearest` and `top`.

Every item ID is stable, unique, non-empty, and at most 128 bytes. Increment an
item's `revision` when retained content may change measured height. Appends,
prepends, removals, and revision changes preserve GPUI's measured-height cache
for unaffected IDs. Collections are bounded to 100,000 items and `overdraw` to
4,096 pixels.

`on_range` emits deduplicated visible `%{first: first, last: last}` ranges with
an exclusive
`last`. Unlike the uniform source-backed primitive below, variable collections
currently require all logical item nodes in each snapshot: unknown offscreen
heights have no truthful placeholder geometry. Remote displays receive this
same complete serializable contract.

`virtual_list/1` presents source-backed uniform collections through GPUI's native uniform-list
layout. Every row has a stable ID and the same declared height; only the visible
range is constructed and laid out natively.

```elixir
<UI.virtual_list
  id="processes"
  label="BEAM processes"
  selected={@selected_pid}
  reveal={@selected_pid}
  reveal_strategy="nearest"
  item_height={48}
  on_change={:process_selected}
  class="h-[480px]"
>
  {Enum.map(@processes, fn process ->
    UI.virtual_list_item(%{
      id: process.pid,
      children: [process.label]
    })
  end)}
</UI.virtual_list>
```

`selected` is controlled and changes emit the selected item ID. `reveal`
requests programmatic scrolling with `nearest`, `top`, `center`, or `bottom`
placement. Up/Down, Home/End, Enter, and Space operate from one listbox tab stop
and skip disabled rows. Pointer selection focuses the list, and native
accessibility exposes listbox and option roles with an active descendant.

`on_activate` opens an item, as a file manager or a mail list does: it receives the
item ID on Enter (once per press, however long it is held) and on a double-click, each
after the item's `on_change`. Both clicks must land on the item, one right after the
other: when the first makes the list move, the second opens nothing. Space only selects.
Disabled items don't activate. Use `Hob.Test.activate/4` to send it in tests. Data tables
and trees have it too.

`disabled={true}` on the whole list, table, tree or code viewer switches it off: no click and
no key chooses, opens, folds or sorts anything. It is drawn at half strength (`opacity-100` in its
class keeps it as it is), and screen readers say that it is disabled. It can still be scrolled: with
the wheel, and with Tab to it and Up/Down, Page Up/Page Down, Home/End (a table and a code viewer
with Left/Right too).
On one item it does the same for that item, without the look.

A control in an item (a `UI.button`, a checkbox, an input) works in a disabled list too, unless it
is disabled itself. It keeps its clicks and its keys:
clicking it neither selects nor activates the item, and the collection's keys work only
while the collection itself has the focus. Text and pictures in an item are the item's. A
screen reader selects an item by clicking it, whatever it holds.

The list itself must have a fixed or maximum height. Rows that differ from
`item_height` violate the uniform-list contract. Filtering and sorting may
replace or reorder children while scroll state remains attached to the list's
stable ID.

### Source-backed lists

Rendering is not the only cost of a large collection: putting every child—or
the full source model—into the assigns also serializes it into every local or
remote snapshot. Source-backed lists keep the full model in a supervised source
process and put only the current loaded slice in assigns.
`Hob.UI.Collection.Source` and `Hob.UI.Collection.Selection` can keep the
correlated count/offset/children and ID/index pairs together before those values
are passed to a component.

```elixir
<UI.virtual_list
  id="records"
  label="Records"
  total_count={@total_count}
  offset={@loaded_offset}
  overscan={8}
  selected={@selected_id}
  selected_index={@selected_index}
  reveal={@selected_id}
  reveal_index={@selected_index}
  item_height={40}
  on_change={:record_selected}
  on_range={:records_range}
  class="h-[480px]"
>
  {Enum.map(@loaded_rows, &row/1)}
</UI.virtual_list>
```

`on_range` emits `%{first: first, last: last}` with an exclusive `last` index.
The requested range already includes `overscan`. The source responds by loading
a contiguous slice, setting `offset` to `first`, and replacing `loaded_rows`.
`selected_index` and `reveal_index` preserve controlled selection and distant
reveal while the selected row is unloaded. Placeholder rows retain the correct
scroll geometry until the requested slice arrives. Arrow navigation uses the
loaded overscan; Home and End activate only when the corresponding endpoint is
loaded. Applications can perform global jumps by changing the controlled
selection and reveal index.

Use `Hob.Test.range/5` to request ranges without a native display:
`range(window, :records_range, 0, 20)`. Native range
events are coalesced per render cycle and use the same protocol over remote
displays.

### Source-backed data tables

`data_table/1` adds fixed headers, horizontal scrolling, explicit column widths,
numeric alignment, sorting events, and grid accessibility to the uniform
source-backed collection contract. Column definitions precede loaded rows, and
every row contains one child per column:

```elixir
<UI.data_table
  id="processes"
  label="BEAM processes"
  total_count={@total_count}
  offset={@loaded_offset}
  selected={@selected_id}
  selected_index={@selected_index}
  selected_column={@selected_column}
  reveal={@selected_id}
  reveal_index={@selected_index}
  sort_column={@sort_column}
  sort_direction={@sort_direction}
  on_change={:process_selected}
  on_cell_change={:cell_selected}
  on_sort={:process_sorted}
  on_range={:process_range}
  class="h-[480px]"
>
  <UI.table_column id="pid" label="Process" width={140} />
  <UI.table_column id="memory" label="Memory" width={120} align="right" sortable={true} />
  {Enum.map(@loaded_rows, fn row ->
    UI.table_row(%{id: row.id, children: [row.pid, row.memory]})
  end)}
</UI.data_table>
```

Widths are display pixels and each column is bounded from 24 to 2,000 pixels.
Sortable headers emit their stable column ID through `on_sort`; controlled
`sort_column` and `sort_direction` (`none`, the default, `ascending` or `descending`) expose the
current order. Row selection emits the row ID. Cell selection and Left/Right
navigation emit `[row_id, column_id]` through `on_cell_change`, while Up/Down,
Home/End, Enter, and Space follow the source-backed row rules.

The native accessibility tree uses grid, row, column-header, and grid-cell roles
with one-based row and column indexes and total grid dimensions. Use
`Hob.Test.table_sort/4`, `Hob.Test.table_cell_select/5`, and
`Hob.Test.range/5` for deterministic tests. Full row models remain in the
source process; snapshots contain only column definitions and the loaded row
slice.

How a table looks beyond its colours (`theme_colors`, see
[Your own colours](layout-styling-and-presentation.html#your-own-colours)):

- `cell_padding={8}`: the space at the left and right of every cell, the header's
  included (default 12).
- `sort_arrow="icon"`: a small arrow drawn 6 points after the sorted column's name, 8
  wide, instead of a `▲` or `▼` in the name's own text (`"text"`, the default). Screen
  readers hear it as the header's description.
- `scrollbar="always"`: scrollbars for the rows and the columns, see below.
- A column's text classes style its header:
  `<UI.table_column class="text-[12px] font-semibold" ... />`.
- A border colour on a row (`<UI.table_row class="border-[#cbd5e1]" ... />`) is the
  colour of the line under it.

### Scrollbars

Lists and tables show no scrollbar for their rows unless asked. `scrollbar="always"` on
`virtual_list/1` or `data_table/1` draws one over the right edge while the rows overflow,
as on a `<scroll>` ([Scrolling](layout-styling-and-presentation.html#scrolling)). It takes
no room: leave about 14 points free at the right of the rows. A table whose columns are
wider than it gets one over the bottom edge too, over the last row that shows. Without
`scrollbar="always"` that one shows as the system has them: on a Mac always, or only
while the columns scroll.

### Accessible trees

`tree/1` and `tree_item/1` apply the same uniform-height, source-backed range,
selection, and reveal contracts to hierarchical collections. The source emits a
flattened visible slice; each item declares its hierarchy and accessibility
metadata:

```elixir
<UI.tree
  id="files"
  label="Repository files"
  total_count={@total_count}
  offset={@loaded_offset}
  selected={@selected_id}
  selected_index={@selected_index}
  reveal={@selected_id}
  reveal_index={@selected_index}
  on_change={:file_selected}
  on_toggle={:directory_toggled}
  on_range={:file_range}
  class="h-[480px]"
>
  {Enum.map(@loaded_entries, fn entry ->
    UI.tree_item(%{
      id: entry.id,
      parent_id: entry.parent_id,
      level: entry.level,
      branch: entry.branch?,
      expanded: entry.expanded?,
      position: entry.position,
      set_size: entry.set_size,
      children: [entry.label]
    })
  end)}
</UI.tree>
```

`on_change` emits the selected item ID. `on_toggle` requests controlled branch
expansion or collapse; the application updates its source model and visible
slice. A double-click on a branch toggles it, so `on_activate` hears a double-click on
a leaf only, and Enter on either. Left collapses an expanded branch or selects its
loaded parent. Right expands a collapsed branch or selects its first loaded, enabled
child. Up and Down skip disabled items, while Home and End retain the source-backed
endpoint rules. Native accessibility exposes tree and tree-item roles plus level,
expanded, selected, position-in-set, and set-size metadata.

Use `Hob.Test.change/4`, `Hob.Test.select/4`, and `Hob.Test.range/5` for
deterministic tree tests. All three event paths are forwarded unchanged by
remote displays.

### Source-backed code and diff viewers

`code_viewer/1` specializes the uniform source-backed collection contract for
monospaced source text and unified diffs. Lines do not wrap. `max_columns`
provides stable horizontal geometry even when the longest line is not in the
loaded slice, while `tab_width` controls deterministic tab expansion.

```elixir
<UI.code_viewer
  id="preview"
  label="File preview"
  mode="diff"
  total_count={@total_count}
  offset={@loaded_offset}
  selected={@selected_id}
  selected_index={@selected_index}
  reveal={@selected_id}
  reveal_index={@selected_index}
  max_columns={@max_columns}
  tab_width={4}
  on_change={:line_selected}
  on_range={:preview_range}
  on_copy={:line_copied}
  class="h-[480px]"
>
  {Enum.map(@loaded_lines, fn line ->
    UI.code_line(%{
      id: line.id,
      number: line.number,
      text: line.text,
      kind: line.kind
    })
  end)}
</UI.code_viewer>
```

Modes are `plain` and `diff`. Diff line kinds are `addition`, `deletion`,
`context`, and `hunk`; plain viewers can additionally use `debug`, `info`,
`warning`, and `error` for theme-aware semantic log presentation. Line numbers
are optional. Up/Down, Page Up/Page Down,
Home/End, Enter, and Space use one accessible listbox tab stop and preserve the
source-backed endpoint rules. Pointer selection emits the stable line ID.

Ctrl/Cmd+C writes the selected loaded line to the clipboard on the display
machine. This is intentionally display-local for remote sessions. If
`on_copy` is set, the viewer emits an acknowledgement after requesting the
platform write. Tests use `Hob.Test.select/4`, `Hob.Test.range/5`, and
`Hob.Test.copy_selected_line/3`; deterministic helpers do not access the host
clipboard.

## In a `Hob.View`

The elements are the same. An event has another name, and the text in it comes to
`handle_event(name, event, assigns)`. What `event.value` holds is mostly what a window gets as the third element:

| In a window | In a view | `event.value` |
| --- | --- | --- |
| `on_change={:row}` | `phx-change="row"` | The ID of the chosen row, item or line |
| `on_activate={:open}` | `phx-activate="open"` | The ID |
| `on_toggle={:folder}` | `phx-toggle="folder"` | The ID of the branch |
| `on_range={:rows}` | `phx-range="rows"` | `%{first: first, last: last}` |
| `on_sort={:sort}` | `phx-sort="sort"` | The ID of the column |
| `on_cell_change={:cell}` | `phx-cell-change="cell"` | `[row_id, column_id]` |
| `on_copy={:copied}` | `phx-copy="copied"` | None |

The helpers of `Hob.Test` take the runtime and the name: `range(runtime, "rows", 0, 20)`.

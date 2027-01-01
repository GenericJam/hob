# Events of a window

What the elements of a `Hob.Window` can tell it. A `Hob.View` uses `phx-click` and `handle_event/3`
instead; the other guides about controls show those names.

One rule covers them all: **`on_click={tag}` arrives as `{:click, tag, info}`**. The word after `on_` is
the first element of the message, the tag is any term and comes back as it was, and all of them
come to `c:Hob.Window.handle_info/2`.

```elixir
~HOB"""
<Hob.UI.input id="name" label="Name" value={@name} on_change={:name} on_submit={:save} />
"""

def handle_info({:change, :name, name}, socket), do: {:noreply, Socket.assign(socket, :name, name)}
def handle_info({:submit, :save, name}, socket), do: {:noreply, save(socket, name)}
```

## All of them

The third element is what was entered or chosen, or `info`: a map of facts about what happened. `info`
is always there, also when it is empty.

| Attribute | On | Arrives as | When |
|---|---|---|---|
| `on_click` | `<div>`, `<button>`, `UI.button` and others | `{:click, tag, info}`, with the keys held in `info.modifiers` | A click, or Enter or Space on a button |
| `on_change` | Every control that holds a value | `{:change, tag, value}` | The user edited it: a text, a choice, the chosen row, whether a dialog is open |
| `on_submit` | `UI.input`, `<text_surface>` | `{:submit, tag, text}` | Enter. Not on a `multiline` input with `submit_policy="newline"`, where Enter makes a new line |
| `on_search` | `UI.combobox` | `{:search, tag, text}` | Its search text changed |
| `on_release` | `UI.slider` | `{:release, tag, number}` | It was let go |
| `on_select` | `Overlay.dropdown_menu` | `{:select, tag, value}` | An item was chosen |
| `on_confirm` | `Overlay.dialog` | `{:confirm, tag, info}` | Enter, while no control in it has the focus |
| `on_activate` | `UI.virtual_list`, `UI.data_table`, `UI.tree` | `{:activate, tag, id}` | A row was opened: Enter or a double click |
| `on_toggle` | `UI.tree` | `{:toggle, tag, id}` | A branch should fold or unfold |
| `on_sort` | `UI.data_table` | `{:sort, tag, column_id}` | The head of a sortable column was clicked |
| `on_cell_change` | `UI.data_table` | `{:cell_change, tag, [row_id, column_id]}` | A cell was chosen |
| `on_range` | Lists, tables, trees, `UI.code_viewer` | `{:range, tag, info}`, with `first` and `last` | Other rows are needed, or the tag is another |
| `on_link` | `UI.rich_text` | `{:link, tag, link}` | A link was followed |
| `on_focus`, `on_blur` | `UI.input`, `<text_input>`, `<text_surface>`, `<button>` with an `id` | `{:focus, tag, info}`, `{:blur, tag, info}` | It got the focus, or lost it |
| `on_pointer` | `<div>` with an `id` | `{:pointer, tag, info}`, with `phase`, `x`, `y`, `width` and `height` | The primary button went down on it, moved while held, went up |
| `on_bounds` | `<div>`, `<span>`, `<scroll>`, `<list>`, `<item>` and `<button>`, with an `id` | `{:bounds, tag, info}`, with `x`, `y`, `width` and `height` | It was laid out at another place or size, or the tag is another |
| `on_scroll` | `<scroll>` | `{:scroll, tag, info}`, with `offset_y`, `max_offset_y`, `viewport_height` and `content_height` | It moved, or its size or content changed |
| `on_keydown`, `on_keyup` | `<text_input>` | `{:keydown, tag, info}`, `{:keyup, tag, info}`, with `key` | A key in the field |
| `on_drag_start`, `on_drag_end` | `<div>`, `<list>` and `<item>` with a `drag_id` | `{:drag_start, tag, info}`, `{:drag_end, tag, info}`, with `drag_id` | It is being dragged; it was let go, wherever that was |
| `on_drag_over`, `on_drop` | `<div>`, `<list>` and `<item>` with an `id` | `{:drag_over, tag, info}`, `{:drop, tag, info}`, with `drag_id` and `side` | Something with a `drag_id` is over it, or was dropped on it |
| `on_drag_enter`, `on_drag_over`, `on_drag_leave`, `on_drop` | `UI.drop_target` | The same names, with `x` and `y`, and `paths` on `:drag_enter` and `:drop` | Files of another program are over it, or were dropped on it |
| `on_copy` | `UI.button` with `clipboard_text`, `UI.code_viewer` | `{:copy, tag, info}` | A text was put on the clipboard |
| `on_paste` | `UI.button` | `{:paste, tag, info}`, with `text` and `paths` | It was pressed: here is what is on the clipboard |
| `on_file` | `UI.button` | `{:file, tag, result}` | It was pressed, and the user picked a file, or didn't |
| `on_transaction` | `<text_surface>` | `{:transaction, tag, info}`, with `transaction` and `revision` | The user edited the text; the buffer has it already |
| `on_selection` | `<text_surface>` | `{:selection, tag, info}`, with `selections` and `revision` | Something else is selected, or the caret moved |
| `on_viewport` | `<text_surface>` | `{:viewport, tag, info}`, with `viewport` and `revision` | Other rows are on the screen |
| `on_caret` | `<text_surface>` | `{:caret, tag, info}`, with `caret` and `revision` | The caret is at another place in the window |
| `on_geometry` | `<text_surface>` with `geometry_ranges` | `{:geometry, tag, info}`, with `ranges` and `revision` | Those ranges are at another place in the window |
| `on_hit` | `<text_surface>` | `{:hit, tag, info}`, with `position` and `revision` | The text was clicked there |

An attribute that a lowercase tag doesn't have is a compile error. A control without the event it needs fails to
render, and the log names it (`Hob.Element.RefusedError`).

## What to know

- **Only a change is answered.** After `{:change, tag, value}` the window is always drawn again, and
  the control shows what your assigns say. To refuse an edit, change nothing.
- **A control shows your assigns, not the event.** After `on_toggle` the branch stays as it was until
  you render it with another `expanded`; `on_sort` sorts nothing by itself.
- **The change comes first.** A double click on a row sends its `:change` and then its `:activate`, and
  Enter in a field comes after the last edit. The order is the one it happened in.
- **A slow window skips what is out of date.** Of several `:range`, `:bounds` or `:scroll` with the same
  tag that waited, only the newest comes, and so for a text's `:selection`, `:viewport`, `:caret` and
  `:geometry`. So give two lists two tags. A pointer's `:move` and the `:drag_over` of files are replaced
  the same way, but never a `:down`, an `:up` or a `:drop`. Every other event always comes.
- **After a crash the places come again.** The new process gets the `:range`, `:bounds`, `:scroll` and the
  others as in a new window. A drag that was under way ends without its `:drag_start`.
- **A text may be any bytes.** What isn't UTF-8, as in some files' names on Linux, is shown as `\uFFFD`. A
  field sends what it shows, so keep the path itself in your assigns.
- **A file's path can be an `id`, a `drag_id` or the `value` of a choice,** whatever bytes it has, and comes
  back as it was. The inspector shows one that isn't UTF-8 as `\x:caf\xE9.jpg`, and a test finds it by both.
  A `drag_id` takes at most 512 bytes, where a byte that isn't UTF-8 counts as four. In a `Hob.View` they
  must be UTF-8 without a zero byte: take a number there, or a hash of the path.
- **Another tag is told again.** With `on_bounds={{:canvas, page.id}}` the place is told for each page, though
  nothing moved, and so are `:range`, `:scroll`, `:viewport`, `:caret` and `:geometry`. So don't put into
  the tag of `on_range` what its own handler changes, such as a counter: the list would ask without end.
- **Keep a tag small.** It goes along with each event, so 2 MB in the tag of an `on_pointer` are copied at
  each move.
- **Enter in a `<text_surface>`** sends `:submit` and makes a new line too, unless it has
  `submit_policy="submit"`.
- **`on_drag_over` alone takes no drop.** An element that only shows what is over it may have it without
  `on_drop`; what is let go there is lost.
- **Places are in template points,** the unit of `w-[100px]`.
- **`{:window, :focus}` is the window's own**, and has no tag. `on_focus` is a field's.

## One of each

A field that is saved when the user leaves it:

```elixir
<Hob.UI.input id="title" label="Title" value={@title} on_change={:title} on_blur={:save} />

def handle_info({:blur, :save, _info}, socket), do: {:noreply, save(socket)}
```

`on_focus` is written the same way.

A combobox that searches a database:

```elixir
<Hob.UI.combobox id="city" label="City" value={@city} options={@found} on_change={:city} on_search={:find} />

def handle_info({:search, :find, text}, socket),
  do: {:noreply, Socket.start_async(socket, :found, fn -> Cities.search(text) end)}
```

A slider that does the slow part once:

```elixir
<Hob.UI.slider id="size" label="Size" value={@size} on_change={:size} on_release={:draw} />

def handle_info({:release, :draw, size}, socket), do: {:noreply, make_thumbnails(socket, size)}
```

A dropdown menu. Its open state is a change like any other:

```elixir
<Hob.UI.Overlay.dropdown_menu id="more" label="More" open={@open} on_change={:more} on_select={{:file, @path}}>
  <:trigger><button id="more-button"><text>More</text></button></:trigger>
  <:item value="copy">Copy</:item>
  <:item value="delete">Delete</:item>
</Hob.UI.Overlay.dropdown_menu>

def handle_info({:select, {:file, path}, "delete"}, socket), do: {:noreply, delete(socket, path)}
```

A dialog that Enter answers:

```elixir
<Hob.UI.Overlay.dialog id="sure" title="Delete it?" open={@asking} on_change={:asking} on_confirm={:delete}>
  <:content><text>It can't be undone.</text></:content>
</Hob.UI.Overlay.dialog>

def handle_info({:confirm, :delete, _info}, socket), do: {:noreply, delete(socket)}
```

A tree of folders:

```elixir
<Hob.UI.tree id="files" label="Files" selected={@file} on_change={:file} on_toggle={:folder} on_activate={:open}>
  {@items}
</Hob.UI.tree>

def handle_info({:toggle, :folder, id}, socket), do: {:noreply, fold_or_unfold(socket, id)}
def handle_info({:activate, :open, id}, socket), do: {:noreply, open(socket, id)}
```

A table that sorts:

```elixir
<Hob.UI.data_table id="files" label="Files" on_sort={:sort} on_change={:row} on_cell_change={:cell}>
  {@columns ++ @rows}
</Hob.UI.data_table>

def handle_info({:sort, :sort, column}, socket), do: {:noreply, sort_by(socket, column)}
def handle_info({:cell_change, :cell, [row, column]}, socket), do: {:noreply, Socket.assign(socket, :cell, {row, column})}
```

A list that loads as it scrolls. It asks for the rows it is about to show, as two numbers counted
from 0, `last` not included. So a list of 100,000 rows costs what its visible ones cost:

```elixir
<Hob.UI.virtual_list
  id="log"
  label="Log"
  total_count={@count}
  offset={@offset}
  on_range={:load}
>
  {@items}
</Hob.UI.virtual_list>

def handle_info({:range, :load, %{first: first, last: last}}, socket),
  do: {:noreply, Socket.assign(socket, offset: first, items: items(first, last - first))}
```

Text with a link (`Hob.Text.RichRun` says which part, and what its `link` is):

```elixir
<Hob.UI.rich_text id="about" label="About" text={@text} runs={@runs} on_link={:follow} />

def handle_info({:link, :follow, link}, socket), do: {:noreply, open_url(socket, link)}
```

hob does nothing with the link itself. `open_url/3` opens only `https`, `http` and `mailto`, because the text
can be somebody else's, and a link with another scheme reaches other programs on the computer.

A bar between two panes that can be dragged. `x` counts from the bar, which moves along with the pane,
so each move is a difference from where it was pressed:

```elixir
<div id="gap" class="w-[8px] h-full cursor-move" on_pointer={:gap}></div>

def handle_info({:pointer, :gap, %{phase: :down, x: x}}, socket), do: {:noreply, Socket.assign(socket, :pressed, x)}
def handle_info({:pointer, :gap, %{phase: :up}}, socket), do: {:noreply, socket}

def handle_info({:pointer, :gap, %{phase: :move, x: x}}, socket),
  do: {:noreply, Socket.update(socket, :width, &(&1 + x - socket.assigns.pressed))}
```

A picture made as large as the room there is for it:

```elixir
<div id="room" class="w-full grow" on_bounds={:room}>...</div>

def handle_info({:bounds, :room, %{width: width, height: height}}, socket),
  do: {:noreply, Socket.assign(socket, :room, {width, height})}
```

A page number that follows the scrolling:

```elixir
<scroll id="pages" class="w-full h-full" on_scroll={:pages}>...</scroll>

def handle_info({:scroll, :pages, %{offset_y: y}}, socket),
  do: {:noreply, Socket.assign(socket, :page, trunc(y / 800) + 1)}
```

A field that Escape empties. `key` is what the key types, or its name. The keys held with it aren't told,
and shortcuts don't belong here. `on_keyup` is written the same way:

```elixir
<text_input id="find" value={@find} on_change={:find} on_keydown={:find_key} />

def handle_info({:keydown, :find_key, %{key: "escape"}}, socket), do: {:noreply, Socket.assign(socket, :find, "")}
def handle_info({:keydown, :find_key, _info}, socket), do: {:noreply, socket}
```

Rows that can be put in another order. `side` is `:before` or `:after` the middle of the row it is over:
left and right of it, or above and below with `drop_axis="vertical"`. Such a drag stays in its window.
With `on_drop` on the `<list>` around them, what is let go below the last row arrives too:

```elixir
<item
  :for={page <- @pages}
  id={"page-" <> page.id}
  drag_id={page.id}
  drop_axis="vertical"
  on_drag_start={{:drag, page.id}}
  on_drag_over={{:mark, page.id}}
  on_drag_end={:unmark}
  on_drop={{:move_to, page.id}}
>
  <text>{page.title}</text>
</item>

def handle_info({:drag_start, {:drag, id}, _info}, socket), do: {:noreply, Socket.assign(socket, :dragged, id)}
def handle_info({:drag_over, {:mark, id}, %{side: side}}, socket), do: {:noreply, Socket.assign(socket, :mark, {id, side})}
def handle_info({:drag_end, :unmark, _info}, socket), do: {:noreply, Socket.assign(socket, dragged: nil, mark: nil)}

def handle_info({:drop, {:move_to, id}, %{drag_id: moved, side: side}}, socket),
  do: {:noreply, move(socket, moved, side, id)}
```

Files from the file manager. A path is a binary and needn't be UTF-8: show it as it is, and open the file
with it as it came. Of more than 100,000 files, or 16 MiB of paths, nothing is taken, and `:drop` has
`refused` in place of `paths`:

```elixir
<Hob.UI.drop_target id="add" on_drag_enter={:over} on_drag_leave={:away} on_drop={:add}>
  <text>Drop files here</text>
</Hob.UI.drop_target>

def handle_info({:drag_enter, :over, %{paths: paths}}, socket), do: {:noreply, Socket.assign(socket, :over, paths)}
def handle_info({:drag_leave, :away, _info}, socket), do: {:noreply, Socket.assign(socket, :over, nil)}
def handle_info({:drop, :add, %{paths: paths}}, socket), do: {:noreply, add(socket, paths)}
def handle_info({:drop, :add, %{refused: :too_large}}, socket), do: {:noreply, Socket.assign(socket, :hint, "Too many files")}
```

`on_drag_over` comes with each move, `x` and `y` counted from the top left of the window.

Buttons for the clipboard. `text` is `nil` if there is none. `paths` are files that were copied, on macOS
and Windows; macOS may give their names as `text` too. On Linux `paths` is empty, and the names come as
`text` if the file manager offers them so. Of more than 16 MiB, or 100,000 files, there is only `refused: :too_large`:

```elixir
<Hob.UI.button id="copy" label="Copy" clipboard_text={@path} on_copy={:copied} />
<Hob.UI.button id="paste" label="Paste" on_paste={:pasted} />

def handle_info({:copy, :copied, _info}, socket), do: {:noreply, Socket.assign(socket, :hint, "Copied")}
def handle_info({:paste, :pasted, %{text: text}}, socket) when text != nil, do: {:noreply, Socket.assign(socket, :text, text)}
def handle_info({:paste, :pasted, _info}, socket), do: {:noreply, socket}
```

A button that reads one file. `file_max_bytes` is 10 MiB, and 25 MiB at most:

```elixir
<Hob.UI.button id="logo" label="Choose a logo" on_file={:logo} />

def handle_info({:file, :logo, {:ok, %{name: name, data: data}}}, socket), do: {:noreply, use_logo(socket, name, data)}
def handle_info({:file, :logo, :cancelled}, socket), do: {:noreply, socket}
def handle_info({:file, :logo, {:error, reason}}, socket), do: {:noreply, Socket.assign(socket, :hint, reason)}
```

An editor ([Editable text](editable-text.md) explains buffers). The text changes in the buffer before the
window hears of it, so there is nothing to assign and nothing to refuse. The values are structs of
`Hob.Text`:

```elixir
<text_surface
  id="note"
  buffer={@buffer}
  geometry_ranges={@mistakes}
  on_transaction={:edited}
  on_selection={:selected}
  on_viewport={:rows}
  on_caret={:caret}
  on_geometry={:mistakes}
  on_hit={:clicked}
/>

# Unsaved from here on.
def handle_info({:transaction, :edited, %{revision: revision}}, socket),
  do: {:noreply, Socket.assign(socket, :edited, revision)}

# "Line 3" in a status bar.
def handle_info({:selection, :selected, %{selections: [selection]}}, socket),
  do: {:noreply, Socket.assign(socket, :line, selection.head.line + 1)}

# The numbers of the lines beside it.
def handle_info({:viewport, :rows, %{viewport: viewport}}, socket),
  do: {:noreply, Socket.assign(socket, :rows, {viewport.first_visible_row, viewport.last_visible_row})}

# A list of completions goes under the caret.
def handle_info({:caret, :caret, %{caret: caret}}, socket),
  do: {:noreply, Socket.assign(socket, :popup, {caret.x, caret.y + caret.height})}

# A button beside each mistake.
def handle_info({:geometry, :mistakes, %{ranges: ranges}}, socket),
  do: {:noreply, Socket.assign(socket, :places, Enum.map(ranges, & &1.rectangles))}

def handle_info({:hit, :clicked, %{position: position}}, socket),
  do: {:noreply, show_help(socket, position)}
```

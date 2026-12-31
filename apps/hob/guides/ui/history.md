# Back and forward history

`Hob.History` keeps a list of places a window or pane has visited, so users can step back and
forward the way they do in browsers and file managers. Unlike a navigation stack, going back
keeps the forward entries; visiting a different place clears them.

A place is any Elixir term that your window knows how to render again (for example a folder
path, a record ID, or a tuple).

## Basic use

```elixir
alias Hob.History

history =
  History.new("/home")
  |> History.go("/home/documents")
  |> History.go("/home/downloads")

History.current(history)   #=> "/home/downloads"
History.back?(history)     #=> true
History.forward?(history)  #=> false

history = History.back(history)
History.current(history)             #=> "/home/documents"
History.entries(history, :back)      #=> ["/home"]
History.entries(history, :forward)   #=> ["/home/downloads"]
```

Visiting the current place again with `History.go/2` is a no-op and preserves the forward
entries. Equality uses `===`, so `1` and `1.0` are distinct.

## Limit and drop-down navigation

By default a history keeps 50 entries, dropping the oldest entries at the back when a new
place pushes it past the limit. Pass `:limit` to change that:

```elixir
history = History.new("/a", limit: 20)
```

`History.entries/2` returns `:back` or `:forward` entries nearest to the current place first,
matching the order of a browser's drop-down list. Clicking the `n`th item (1-based) jumps to it:

```elixir
History.jump(history, -n)  # n steps back
History.jump(history, n)   # n steps forward
```

`History.jump/2` clamps at both ends so it always matches stepping `back/1` or `forward/1`
repeatedly.

## Replacing and removing places

Use `History.replace/2` when the current place changes without the user going anywhere (a search
being typed, a redirect). It touches that entry only, so after renaming a folder the other entries
still have its old name. On an empty history it inserts the new place as the current entry.

A redirect to the place the user came from leaves no Back that goes nowhere: an entry equal to the
current one beside it counts as not there. Replacing once more, as while typing, brings it back.

Use `History.remove/2` or `History.reject/2` when places stop existing (such as a deleted
folder):

```elixir
history = History.remove(history, deleted_path)
history = History.reject(history, &(not File.dir?(&1, [:raw])))
```

`History.reject/2` evaluates its predicate once per entry. If the current place is removed, it
lands on the nearest surviving entry behind it, or ahead of it if none remain behind. If every
entry is removed, `History.empty?/1` is `true` and `History.current/1` is `nil`. Check
`History.empty?/1` when `nil` is also a valid place in your app.

The same holds here: after A, B, A, removing B leaves one A.

## Multiple panes in a window

`Hob.History.Assigns` stores named histories inside a plain `assigns` map under the single key
`:hob_histories`. Because it takes the assigns map directly, the same calls work when updating
`socket.assigns` in event handlers or reading directly from `assigns` when rendering views and
menus:

```elixir
alias Hob.History.Assigns

assigns =
  %{}
  |> Assigns.put(:left, "/home")
  |> Assigns.put(:right, "/tmp", limit: 25)

assigns = Assigns.go(assigns, :left, "/home/docs")
Assigns.back?(assigns, :left)     #=> true
Assigns.current(assigns, :right)  #=> "/tmp"
```

Dynamic pane names do not need to be atoms (for example `{:pane, id}` works). Reading or
updating an unknown name raises `KeyError`; use `Assigns.get/2` or `Assigns.fetch/2` when a
history may not exist yet, and `Assigns.delete/2` when closing a pane.

## Platform shortcuts

`Hob.History.Shortcuts` returns each system's back and forward keyboard and mouse bindings as
data:

- `:macos`: `primary-[` / `primary-]` (Command) and mouse back/forward buttons.
- `:windows` and `:linux`: `alt-left` / `alt-right` and mouse back/forward buttons.

```elixir
alias Hob.History.Shortcuts

platform = Shortcuts.platform()
Shortcuts.keyboard(platform, :back)
#=> %{action: :back, kind: :keyboard, shortcut: "alt-left", label: "Alt+Left"}
```

`:shortcut` is in the form a menu item's key takes. A window command can't have `[` and `]` as its
key yet, and the mouse's back and forward buttons don't reach Elixir yet. On macOS GPUI's text
input uses the same two keys to indent and outdent, so it must get them first when it has the focus.

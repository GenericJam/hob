# hob usage rules

Rules for writing a hob app: native desktop windows in Elixir. The guides they name are in
`deps/hob/guides/`.

If you know Phoenix LiveView: `~HOB` looks like HEEx, and a socket has assigns. What differs is marked
**Not LiveView**.

## A window

```elixir
defmodule MyApp.MainWindow do
  use Hob.Window, title: "Notes", size: {480, 600}

  import Hob.UI

  @impl true
  def mount(_args, socket) do
    {:ok, socket |> assign(draft: "", notes: [], next_id: 1) |> focus("draft")}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-3 p-4">
      <.field label="New note">
        <.input id="draft" label="New note" value={@draft} on_change={:draft} on_submit={:add} />
      </.field>
      <.button id="add" variant="primary" disabled={@draft == ""} on_click={:add}>Add</.button>
      <text :if={@notes == []} class="text-muted-foreground">No notes yet</text>
      <div class="flex flex-col flex-1 gap-2 overflow-y-auto">
        <div :for={note <- @notes} class="flex items-center justify-between gap-2">
          <text id={"title-#{note.id}"} class="flex-1 min-w-0 truncate">{note.title}</text>
          <.button id={"delete-#{note.id}"} icon="trash" size="icon" label="Delete" on_click={{:delete, note.id}} />
        </div>
      </div>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :draft, text}, socket), do: {:noreply, assign(socket, draft: text)}
  def handle_info({:submit, :add, _text}, socket), do: {:noreply, add(socket)}
  def handle_info({:click, :add, _info}, socket), do: {:noreply, add(socket)}

  def handle_info({:click, {:delete, id}, _info}, socket) do
    {:noreply, update(socket, :notes, &Enum.reject(&1, fn note -> note.id == id end))}
  end

  defp add(%{assigns: %{draft: ""}} = socket), do: socket

  defp add(%{assigns: %{draft: draft, notes: notes, next_id: id}} = socket) do
    assign(socket, draft: "", notes: notes ++ [%{id: id, title: draft}], next_id: id + 1)
  end
end
```

One module says who the app is, and the app's supervisor starts it with the windows to open first:

```elixir
defmodule MyApp.Windows do
  use Hob.Windows, otp_app: :my_app, name: "Notes", id: "com.example.my-app"
end

# The last child of the supervisor in MyApp.Application
{MyApp.Windows, open: [{:main, MyApp.MainWindow}]}
```

- Use `Hob.Window`. `Hob.View`, `Hob.Application`, `Hob.Runtime`, `handle_event/3` and `phx-*` attributes are
  the older way, which some guides still show. Don't mix the two.
- Each window is a process of its own: `self()` in a callback is the window, and `send/2` reaches it in
  `handle_info/2`. See `concepts/processes.md`.
- **Not LiveView:** `mount/2` gets the arguments the window was opened with, a map, and the socket. It runs
  once, and again if the window's process has crashed.
- **Not LiveView:** a function component has no `attr` and no `slot`. What stands between its tags is
  `{@children}`, and an attribute that may be missing is `assigns[:class]`. Don't import `Phoenix.Component`.
- The app ends by itself when its last window is closed, on macOS only with Quit.

## Events

- **Not LiveView:** there is no `handle_event/3`. `on_click={tag}` arrives in `handle_info/2` as
  `{:click, tag, info}`, `on_change={tag}` as `{:change, tag, value}`, and so for every `on_*`. All of
  them are in the table of `ui/events.md`.
- A tag is any term and comes back as it was. Put the id in it, `on_click={{:delete, note.id}}`: there is
  no `phx-value-*`.
- `info` is a map. The keys held with a click are in `info.modifiers`, a list such as `[:shift]`.
  `:primary` is Command on a Mac and Ctrl elsewhere.
- Controls show your assigns. An `on_change` whose value you don't assign puts the field back, so nobody
  can type in it. To refuse an edit, do just that.
- Don't add a catch-all `handle_info/2`: hob warns of an event that no clause takes.

## Layout and controls

- Standard controls are in `Hob.UI`, and dialogs, menus and tooltips in `Hob.UI.Overlay`. Each but `<.field>`
  and `<.icon>` needs an `id` that is unique in the window, and nearly all a `label`, which screen readers
  read out. That of an input or a select isn't drawn: put `<.field label="Name">` around it. That of a button,
  a checkbox or a switch is. See `ui/forms-and-controls.md`.
- `ui/all-controls.md` has every control with its attributes, which it needs, and their values, such as the
  `variant`s of a button. Look there and not into hob's source.
- Elements are `<div>`, `<text>`, `<button>`, `<img>`, `<scroll>` and a few more, not HTML. A `<text>` takes no
  `on_click`: put a `<div>` around it. A `<button>` has padding and round corners of its own; `p-0` takes the
  padding away. See `ui/templates-and-elements.md`.
- The `value` of an input is a string. That of `<.select options={[{"All", "all"}]}>` is one of its options'
  strings, or `nil`.
- Classes are Tailwind's names for a part of Tailwind. One hob doesn't know is a warning as you compile:
  read it. `ui/layout-styling-and-presentation.md` has the list, under "Styling".
- The outermost element fills the window. Nothing scrolls by itself: give the long part
  `flex-1 overflow-y-auto`, the element around it `flex flex-col`, and each `flex-1` column in between also
  `min-h-0`. In development the log says so if something doesn't fit.
- A long `<text>` beside a button pushes it out of the window. Give the text `flex-1 min-w-0 truncate`, and try
  a long one.
- Take colours that have a name, such as `bg-card`, `bg-muted`, `text-muted-foreground`, `text-destructive`.
  They follow light and dark by themselves. `bg-white` stays white, and in the dark the text on it turns
  light.
- Icons are Lucide's: `<.icon name="folder" />`, or `icon="folder"` on a button. See `ui/icons.md`.
- Long lists: `<.virtual_list>` or `<.data_table>` with `on_range`. See `ui/collections-and-data-views.md`.

## More windows

- From a window: `open_window(socket, name, module, args, title: "Milk")`, `focus_window(socket, name)`,
  `close_window(socket, name)`. They happen once the callback has returned. A name that is open gets the
  focus and isn't opened twice. From elsewhere: `MyApp.Windows.open(name, module, args)`.
- A name is any term but an integer, `nil`, `:self` and `""`: `{:note, 7}` for one window per note.
- To tell another window something, give it `self()` in the arguments, or use `Phoenix.PubSub` or a
  `Registry`. A pid is out of date once that window was restarted: monitor it.
- `handle_close/1` returns `{:close, socket}` or `{:stay, socket}`. It is asked by the close button, by Quit,
  and when something else closes the window. Only a window that closes itself, with `close_window(socket)`,
  isn't asked.

## Files and links

- `open_files(socket, tag)`, `open_folders(socket, tag)` and `save_file(socket, tag, name: "notes.txt")` show the
  system's dialog. The answer is a message with the function's name, `{:open_files, tag, answer}` or
  `{:save_file, tag, answer}`: `{:ok, paths}`, always a list, `:cancelled` or `{:error, reason}`. Write a
  clause for each. `save_file` writes nothing: you do.
- `open_url/2`, `open_file/2` and `show_file/2` hand something to the browser, its program or the file manager.
  A path must be a full one.
- Read and write files with `[:raw]`, as in `File.read(path, [:raw])` and `File.write(path, data, [:raw])`. Without
  it, one call that hangs on a network drive stops every other use of files in the app.
- Pictures are values: `{:ok, picture} = Hob.Picture.decode(bytes)`, in a task for a large one, then
  `<img raster={@picture} label="Cover" class="w-[400px] h-[300px]" />`. It is fitted into both sides in
  whole. With a width alone a tall picture is as high as its shape asks. See
  `ui/resources-and-display-actions.md`.

## Slow work and data

- A callback that takes long stops its own window. Use `start_async(socket, name, fun)`; the result
  arrives in `handle_async(name, {:ok, result} | {:exit, reason}, socket)`.
- **A task ends when its window closes,** and when another starts under the same name. One that writes something
  gets `start_async(socket, name, fun, on_close: :finish)`: it runs to its end, and the app waits for it, up
  to 5 seconds. `{MyApp.Windows, open: [...], close_timeout: 60_000}` makes that a minute, and as long a window
  that hangs isn't reported. Those with one name run one after the other. Once the window is gone nobody
  hears the outcome.
- **A short write, such as one row, belongs straight into `handle_info/2`.** The window can't close in the
  middle of it, and can show a failure. Rescue that: what a callback raises is only logged, and the assigns
  are as before it.
- A process that dies keeps its window on the screen, and **loses its assigns**. What mustn't be lost
  belongs in the database: `Hob.Storage` with `{:ecto_sqlite3, "~> 0.27"}`, and `Hob.Settings` for small
  things. The app's one child is then `{Hob.Storage, repo: ..., windows: ..., then: [...]}`. See
  `concepts/storage.md`.

## Menus and shortcuts

```elixir
import Hob.Menu, only: [item: 3]

def menus(_assigns), do: [{"File", [item("New Note", :new, key: "primary-n")]}, :edit]
def shortcuts(_assigns), do: [{"primary-d", :delete}]
```

- Both arrive as a click with their tag, `{:click, :new, info}`, so one clause serves the button, the menu
  item and the key.
- Keys are written `"primary-n"`, not `Ctrl+N` or `CmdOrCtrl+N`. A menu item's key needs no entry in
  `shortcuts/1`. hob adds Quit itself, and Copy and the like with `:edit`: don't write your own.
  See `ui/menus.md` and `ui/commands-and-shortcuts.md`.

## Check your work

Do all three before you say that it works.

1. **Tests**, without a screen, in `testing/application-tests.md`:

   ```elixir
   defmodule MyApp.MainWindowTest do
     use Hob.Test, async: true

     test "adds a note and deletes it" do
       window = open_window!(MyApp.MainWindow)
       window |> change(:draft, "Milk") |> click(text: "Add")
       assert text(window, id: "title-1") == "Milk"

       click(window, id: "delete-1")
       refute has_element?(window, text: "Milk")
     end
   end
   ```

   A helper takes the tag, or keywords that name the element: `id:`, `text:`. There are no CSS selectors.
   Helpers wait by themselves: no `Process.sleep/1`, but `await_async/1` for a task. More of them:
   `submit(window, tag, text)` for Enter, `press_shortcut(window, "primary-n")`, `assigns(window)`,
   `send_view(window, message)`, `close_window(window)`, which gives `:closed` or `:open`,
   `answer_dialog(window, tag, {:ok, [path]})` for a file dialog, and `window!(window, {:note, 7})` for a window
   that this one opened. `open_window!` starts windows of its own: `MyApp.Windows` is the app's, and doesn't
   know them.

   `mix test` starts the app too, so give its windows no screen:
   `config :my_app, MyApp.Windows, native: Hob.Test.Native`, for the `:test` environment.
2. **What the compiler and the running app say.** If `render/1` raises, or an element in it can't work, the
   window goes back to the state before; if it is the first render, it doesn't open. The log names the element.
3. **The window itself.** Start the app with `HOB_INSPECT=1 mix run --no-halt`. Beside it `mix hob.inspect`
   reads and uses it: `aria_snapshot`, `click ID`, `fill ID TEXT`, `assigns`, and `screenshot FILE`, which needs a
   display, such as that of `xvfb-run`. With `hob_dev` and `bandit` in the project, `mix hob.server` offers the
   same over MCP. Read the state first, and look at a picture for how it looks.

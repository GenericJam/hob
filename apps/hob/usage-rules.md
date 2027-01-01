# hob usage rules

Rules for writing a hob app: native desktop windows in Elixir. Short on purpose. Each rule names its
guide, `deps/hob/guides/<name>.md`, for exactly the hob version the app uses.

If you know Phoenix LiveView: `~HOB` is written like HEEx, and a socket has assigns. What differs is
marked **Not LiveView**.

## A window

```elixir
defmodule MyApp.MainWindow do
  use Hob.Window, title: "Notes", size: {480, 600}

  import Hob.UI

  @impl true
  def mount(_args, socket), do: {:ok, assign(socket, draft: "", notes: [], saved: nil)}

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-3 p-4">
      <.input id="draft" label="New note" value={@draft} on_change={:draft} on_submit={:add} />
      <.button id="add" disabled={@draft == ""} on_click={:add}>Add</.button>
      <div :for={note <- @notes} id={"note-#{note.id}"} class={["p-2", note.done && "line-through"]}>
        <text>{note.title}</text>
        <.button id={"delete-#{note.id}"} on_click={{:delete, note.id}}>Delete</.button>
      </div>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :draft, text}, socket), do: {:noreply, assign(socket, :draft, text)}
  def handle_info({:submit, :add, _text}, socket), do: {:noreply, add(socket)}
  def handle_info({:click, :add, _info}, socket), do: {:noreply, add(socket)}
  def handle_info({:click, {:delete, id}, _info}, socket), do: {:noreply, delete(socket, id)}

  # add/1 and delete/2 are ordinary functions that return the socket.
end
```

- Use `Hob.Window`. `Hob.View`, `Hob.Application`, `Hob.Runtime` and `phx-*` attributes are the older
  way and will be removed. Don't mix the two.
- Each window is a process of its own: `self()` in a callback is the window, and `send/2` reaches it in
  `handle_info/2`. See `concepts/processes.md`.
- **Not LiveView:** `mount/2` gets the arguments the window was opened with, and the socket.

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
- Don't add a catch-all `handle_info/2`. hob warns in development of an event that no clause takes, and a
  catch-all hides a mistyped tag.

## Layout and controls

- Standard controls are in `Hob.UI`. Each needs an `id` that is unique in the window, and nearly all need
  a `label`, which screen readers read out. See `ui/forms-and-controls.md`.
- Elements are `<div>`, `<text>`, `<button>`, `<img>`, `<scroll>` and a few more, not HTML.
  See `ui/templates-and-elements.md`.
- Classes are Tailwind's names for a part of Tailwind. One hob doesn't know is logged as "unsupported
  Hob classes": read the output. `ui/layout-styling-and-presentation.md` has the list.
- The colours of your own elements don't follow dark mode by themselves. Give the text a colour where you
  give the background one.
- Long lists: `UI.virtual_list` or `UI.data_table` with `on_range`. See `ui/collections-and-data-views.md`.

## More windows

- One `Hob.Windows` under the app's supervisor. From a window: `open_window(socket, name, module, args)`,
  `focus_window/2`, `close_window/2`. They happen once the callback has returned. A name that is open
  gets the focus and isn't opened twice.
- A name is any plain term: `{:note, 7}` for one window per note.
- To tell another window something, give it `self()` in the arguments, or use `Phoenix.PubSub` or a
  `Registry`. A pid is out of date once that window was restarted: monitor it.
- `handle_close/1` returns `{:close, socket}` or `{:stay, socket}`. `close_window/2` on the window itself
  doesn't ask it.

## Slow work, files, data

- A callback that takes long stops its own window. Use `start_async(socket, name, fun)`; the result
  arrives in `handle_async(name, {:ok, result} | {:exit, reason}, socket)`.
- **A write can be lost without a word:** a task is stopped when its window closes, and when another starts
  under the same name. Keep `saving: true` in the assigns while any write runs, deletes too. Until it is
  done, start no other under that name, and let `handle_close/1` return `{:stay, socket}`. Set it back
  when the write failed too, in a last clause `handle_async(_name, _failed, socket)`: otherwise the window
  can never be closed.
- **A short write, such as one row, belongs straight into `handle_info/2`.** There the window can't close
  in the middle of it, and none of the above is needed. The window stands still meanwhile: up to 5 seconds
  if another copy of the app is writing.
- Files that can block, such as on a network drive: `File.write(path, data, [:raw])`. Without `:raw` a
  write that hangs stops every other use of files in the app.
- A process that dies keeps its window on the screen, and **loses its assigns**. What mustn't be lost
  belongs in the database: `Hob.Storage` and Ecto, `Hob.Settings` for small things.
  See `concepts/storage.md`.
- Pictures are values: `{:ok, picture} = Hob.Picture.decode(bytes)`, then `<img raster={@picture}>`. Nothing to name or free.

## Menus and shortcuts

- `menus/1` and `shortcuts/1` describe them from the assigns. Both arrive as a click with their tag, so one
  clause serves the button, the menu item and the key.
- Keys are written `"primary-n"`, not `Ctrl+N` or `CmdOrCtrl+N`. A menu item's key needs no entry in
  `shortcuts/1`. hob adds Quit, Copy and the like. See `ui/menus.md`.

## Check your work

Do all three before you say that it works.

1. **Tests**, without a screen, in `testing/application-tests.md`:

   ```elixir
   use Hob.Test, async: true

   test "adds a note" do
     window = open_window!(MyApp.MainWindow)
     window |> change(:draft, "Milk") |> click(:add)
     assert text(window) =~ "Milk"
   end
   ```

   Helpers take the tag, or an element: `click(window, find!(tree(window), id: "add"))`. There are no CSS
   selectors. They wait by themselves: no `Process.sleep/1`, but `await_async/1` for a task.
2. **The output of the running app.** An element that can't do what the template asks isn't shown, and the
   log says which (`Hob.Element.RefusedError`).
3. **The window itself.** With `hob_dev` in the project, `mix hob.server` lets an agent start the app, read
   its state, click and take pictures. Read the state first, and look at a picture for how it looks.

# Windows and their processes

This is hob's new window core. Its windows are on the screen since 30 December 2026, tried on Linux
(X11) only. Much is still missing, and `Hob.Native.GPUI` has the list. What asks for something
missing says so in the log and isn't shown, so no control looks alive and does nothing. An app that
needs more uses `Hob.Application` and `Hob.Runtime`
([Your first application](first-application.md)), which stay as they are.

To see one: `mix run apps/hob/examples/two_windows/run.exs`.

Every window runs in a process of its own. Inside a window's callbacks `self()` is that
process, so a message, a timer or a subscription started there comes back to that window. A
window that is slow, or that crashes, does so alone.

```mermaid
sequenceDiagram
    participant N as Hob.Native
    participant W as The window's process
    participant C as Hob.Windows
    C->>W: starts it, linked
    W->>N: open(id, options, frame, self())
    W->>C: it is open
    Note over N,W: The user types and clicks
    N->>W: {:hob_events, id}, once
    W->>N: drain(id)
    Note over W: handle_info/2 for every event, then render/1 once
    W->>N: update(id, frame), if it changed
    Note over C: hears of this only when a window opens, closes, dies or gets the focus
    W->>C: close_window, open_window, focus_window
    C->>N: focus(id)
    N->>C: {:hob_focus, id}
    C->>W: {:window, :focus}
```

## Writing one

```elixir
defmodule MyApp.Note do
  use Hob.Window

  alias Hob.Socket

  @impl Hob.Window
  def mount(%{path: path}, _session, socket) do
    {:ok, Socket.assign(socket, path: path, text: File.read!(path), saved: true)}
  end

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-4 p-4">
      <Hob.UI.input id="text" label="Note" value={@text} on_change={:text} />
      <Hob.UI.button id="save" label="Save" on_click={:save} />
    </div>
    """
  end

  @impl Hob.Window
  def handle_info({:change, :text, text}, socket) do
    {:noreply, Socket.assign(socket, text: text, saved: false)}
  end

  def handle_info({:click, :save, _info}, socket) do
    %{path: path, text: text} = socket.assigns
    {:noreply, Socket.start_async(socket, :save, fn -> save(path, text) end)}
  end

  @impl Hob.Window
  def handle_async(:save, {:ok, text}, socket) do
    {:noreply, Socket.assign(socket, :saved, socket.assigns.text == text)}
  end

  def handle_async(:save, {:exit, _reason}, socket), do: {:noreply, socket}

  @impl Hob.Window
  def handle_close(%{assigns: %{saved: true}} = socket), do: {:close, socket}
  def handle_close(socket), do: {:stay, socket}

  defp save(path, text) do
    File.write!(path, text)
    text
  end
end
```

Start one `Hob.Windows` under your supervisor (a second one isn't started) and open windows by name:

```elixir
{:ok, windows} = Hob.Windows.start_link(native: Hob.Native.GPUI, app_name: "Notes")
{:ok, _id, _pid} = Hob.Windows.open(windows, :note, MyApp.Note, %{path: "note.txt"}, title: "Note", size: {600, 400})
```

`Hob.Window.Options` lists the options. A wrong one raises. With `remember: :note` the window opens
where it was when it was last closed, on the displays there are. Opening a name that is open focuses that window. From inside a window use
`Hob.Socket.open_window/5`, `focus_window/2` and `close_window/2`.

## What to know

- **Requests wait for the callback.** `start_async`, `open_window` and the others happen, in
  order, once the callback has returned and its result has been rendered.
- **Events come in batches**, handled one by one and then drawn once.
- **A click brings the keys held**, from a menu item too. Match them if they matter:
  `handle_info({:click, :row, %{modifiers: [:shift]}}, socket)`. A plain click has `[]`.
- **A shortcut is a click too.** `shortcuts/1` describes them from the assigns:
  `{"primary-r", :refresh}` sends `{:click, :refresh, info}`.
- **A window is told how it is:** `{:window, :appearance, :dark}`, `{:window, :state, state}` and
  `{:window, :place, placement}` come when it is on the screen and with each change. Leave out the
  clauses you don't need.
- **To refuse an edit, change nothing.** After a `{:change, tag, value}` the tree is sent even
  if it is the same, and the field goes back to it.
- **A tag is any term,** and comes back as it was: `on_click={{:open, path}}`. `on_click={nil}` is
  no click at all.
- **A slow window gets every edit, late.** The field shows what is typed at once. The window's
  process handles the edits one by one, so at 200 ms each it needs 200 seconds for 1,000 letters.
- **A mistyped tag warns** in development, and does nothing in a release. A problem with the
  menus is logged once, in development too, by its place and kind.
- **`focus(socket, "title")` puts the caret in the field with that `id`,** also in one that this very
  change brings to the screen. It is the way in a `Hob.Window`; `focus_request` is for `Hob.Runtime`.
- **`Hob.Windows.quit(MyApp.Windows)` asks every window,** through `handle_close/1`, and closes none
  before all have agreed. Then the app stops. While developing it only says so in the log
  (`:on_quit`).
- **The system decides which window has the focus.** `focus_window` asks for it, and the window that gets it
  is sent `{:window, :focus}`.
- **Slow work belongs in `start_async/3`.** A slow handler delays no other window, but its own
  window doesn't answer until it is done.
- **Tasks stop with their window**, before `terminate/2`. A callback that closes it starts none.

## When something goes wrong

| What | What happens |
|---|---|
| A callback raises, throws or returns something odd | The window keeps the state it had before it. An error is logged |
| `render/1` or `menus/1` raises | It goes back to the newest state that can be drawn, and forgets what later events changed and asked for |
| `handle_close/1` raises | The window stays open |
| `mount/3` raises or returns `{:error, reason}` | `Hob.Windows.open/5` returns an error. After a crash, the window is given up on and closes |
| The process dies | The window stays where it is, with the focus and its last picture. A new process takes it over with the window's name, ID and arguments. **Its assigns are lost,** and so are events it hadn't handled. If it was being asked to close, the window closes |
| The user acts before the new process shows something | Nothing hears of it. The close button closes the window as soon as the old process has ended, and `terminate/2` with it |
| The native side doesn't take a tree | The newest one is sent again, six times over about 3 seconds. Then one error is logged, and the window shows an old state until its next change |
| It dies again and again | After 5 restarts in 10 seconds the window is closed for good, and the log says so |

Logs name the exception and the line, never its message, the arguments or the assigns. They show
the messages of two exceptions, which hold names from the app's code and no value.
`Hob.Template.MissingAssignError` is a `@name` that isn't in the assigns.
`Hob.Element.RefusedError` is an element that waits for an event it never
gets, as `on_click` on a `<text>`, or one that can't work in a window yet, as a dropdown menu.

## Closing

The close button, `Hob.Windows.close/3` and `close_window/2` from another window all ask
`handle_close/1`. A window that closes itself, and `close(windows, name, force: true)`, don't.
`terminate/2` then has 5 seconds, also when the app stops; `:close_timeout` changes that.
Opening the same name waits until it is done, so this replaces a window:
`socket |> close_window(:note) |> open_window(:note, ...)`.

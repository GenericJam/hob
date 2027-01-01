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
  use Hob.Window, title: "Note", size: {600, 400}

  @impl Hob.Window
  def mount(%{path: path}, _session, socket) do
    {:ok, assign(socket, path: path, text: File.read!(path, [:raw]), saved: true)}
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
    {:noreply, assign(socket, text: text, saved: false)}
  end

  def handle_info({:click, :save, _info}, socket) do
    %{path: path, text: text} = socket.assigns
    {:noreply, start_async(socket, :save, fn -> save(path, text) end, on_close: :finish)}
  end

  @impl Hob.Window
  def handle_async(:save, {:ok, text}, socket) do
    {:noreply, assign(socket, :saved, socket.assigns.text == text)}
  end

  def handle_async(:save, {:exit, _reason}, socket), do: {:noreply, socket}

  @impl Hob.Window
  def handle_close(%{assigns: %{saved: true}} = socket), do: {:close, socket}
  def handle_close(socket), do: {:stay, socket}

  defp save(path, text) do
    File.write!(path, text, [:raw])
    text
  end
end
```

`[:raw]` matters for a file the user chose: without it every file operation of the app goes through
one process of Erlang, and one that doesn't come back, as on a pipe or a network drive that is gone,
stops all the others.

`use Hob.Window` takes the options of `Hob.Window.Options` as the window's own, and imports `~HOB`,
`assign`, `update`, `assign_new`, `start_async`, `cancel_async`, `focus`, `open_files`, `open_folders`,
`save_file`, `open_url`, `open_file`, `show_file`, `announce`, `open_window`, `focus_window` and `close_window` from `Hob.Socket`.

An app has one module with `use Hob.Windows`, which says who it is. Its supervisor starts it with the
windows to open first, and anyone opens more by name:

```elixir
defmodule MyApp.Windows do
  use Hob.Windows, otp_app: :my_app, name: "Notes", id: "com.example.my-app"
end

# In MyApp.Application
children = [{MyApp.Windows, open: [{:note, MyApp.Note, %{path: "note.txt"}}]}]

# Anywhere
{:ok, _id, _pid} = MyApp.Windows.open({:note, "b.txt"}, MyApp.Note, %{path: "b.txt"}, title: "b.txt")
```

A name is any term, as a tag is, but no integer: that is a window's ID. The options given here win
over those after `use Hob.Window`.

`Hob.Window.Options` lists the options. A wrong one raises. With `remember: :note` the window opens
where it was when it was last closed, on the displays there are. Opening a name that is open focuses that window. From inside a window use
`Hob.Socket.open_window/5`, `focus_window/2` and `close_window/2`.

[Application tests](application-tests.html) shows how to test one, without a screen, and
[Inspecting a running app](inspector.html) how to look at it and drive it while it runs.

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
  clauses you don't need. Classes like `bg-background` and `text-muted-foreground` turn dark without it
  ([Light and dark](../ui/layout-styling-and-presentation.md#light-and-dark)).
- **To refuse an edit, change nothing.** After a `{:change, tag, value}` the tree is sent even
  if it is the same, and the field goes back to it.
- **Windows are as large as the user wants text to be.** Someone who has set larger text for all apps
  gets the whole window larger, text and boxes alike, and it follows the setting. So write sizes as
  for anybody, and let a window scroll: at 200 % half as much fits. For a setting of the app's own,
  as a zoom, there is `Hob.Windows.set_ui_scale/2`. A window hears `{:window, :ui_scale, scale}` and
  needn't handle it.
- **`on_submit={tag}` arrives as `{:submit, tag, value}`,** and so for every other event:
  [Events of a window](events.md) has them all.
- **A tag is any term,** and comes back as it was: `on_click={{:open, path}}`. `on_click={nil}` is
  no click at all.
- **A slow window gets every edit, late.** The field shows what is typed at once. The window's
  process handles the edits one by one, so at 200 ms each it needs 200 seconds for 1,000 letters.
- **There is no `handle_event/3`,** nor `handle_call/3` and the like. Defining one in a window is a
  compile error that shows what to write.
- **A mistyped tag warns** in development, and does nothing in a release. A problem with the
  menus is logged once, in development too, by its place and kind.
- **`focus(socket, "title")` puts the caret in the field with that `id`,** also in one that this very
  change brings to the screen. It is the way in a `Hob.Window`; `focus_request` is for `Hob.Runtime`.
- **A dialog for files answers with a message.** `open_files(socket, :import)` shows it, and
  `{:open_files, :import, answer}` comes when the user is done: `{:ok, paths}`, `:cancelled` or
  `{:error, reason}`. The window goes on meanwhile. `open_folders/3` and `save_file/3` work the same.
  `types: [{"Pictures", ["png", "jpg"]}]` offers only those, which checks nothing: look at what you got.
- **`open_url(socket, "https://…")` opens a link in the browser,** `open_file(socket, path)` a file in its
  program, and `show_file(socket, path)` shows it in the file manager. hob opens only `https`, `http` and
  `mailto`, and no programs, unless you say so. Give a tag to hear of it: `open_file(socket, path, tag:
  :export)` sends `{:open_file, :export, {:error, reason}}`, or `:ok`, which needs no clause.
- **`announce(socket, "3 files copied")` has screen readers say it,** for what a user who can't see the
  window would miss.
- **`MyApp.Windows.quit()` asks every window,** through `handle_close/1`, and closes none
  before all have agreed. Then the app stops. In `iex` it only says so in the log (`:on_quit`).
- **The app ends when no window is left,** on macOS only with Quit. All windows count. For an app that goes
  on without one, as with an icon in the tray, there is `on_last_window_closed: :stay`.
- **The system decides which window has the focus.** `focus_window` asks for it, and the window that gets it
  is sent `{:window, :focus}`.
- **A window that doesn't answer its close button for 5 seconds** has the user asked whether to wait or to
  close it. Close kills its process without `terminate/2`, so what wasn't saved is lost.
- **Slow work belongs in `start_async/4`.** A slow handler delays no other window, but its own
  window doesn't answer until it is done. What is quick stays in the handler: a short write to SQLite
  takes a millisecond or two, and then it is done for certain.
- **Tasks stop with their window**, before `terminate/2`. A callback that closes it starts none. That is
  right for a search or a download. In development the log says so, once for each name.
- **A task that writes something gets `on_close: :finish`.** It runs to its end though its window closes or
  crashes, and the app stops only then, after the `:close_timeout` at the latest. Those with the same name
  run one after the other, so an old save never comes after a newer one. `Hob.Socket.start_async/4` shows
  how to save while somebody types. If the system ends the app at once, as when the power fails or the
  session ends, such a task ends too.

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
| `MyApp.Windows` itself dies | All windows close. The supervisor starts it again, and it opens those in `open:` with the arguments given there. Windows that were opened later don't come back |
| It dies again and again | After 5 restarts in 10 seconds the window is closed for good, and the log says so |

In development and tests, the log says what went wrong in full, and names the window as you did. **In
production it doesn't:** it names the exception and the line, never its message, the arguments or the
assigns, and of a window's name only the atoms. All of those can hold what a person typed. The
`:dev_warnings` of `Hob.Windows.start_link/1` decides. What `Hob.Windows.open/5` returns and
`terminate/2` gets has the same shape in both, so what works in a test works in a release: an exception
comes as a `Hob.Window.CrashReport.RedactedError` with its module, and of other reasons only the atoms
are left. The reason in full is in the log.

Two exceptions keep their message everywhere, and come as they are. They hold names from the app's code
and no value. `Hob.Template.MissingAssignError` is a `@name` that isn't in the assigns.
`Hob.Element.RefusedError` is an element that waits for an event it never gets, as `on_click` on a
`<text>`, or one that can't work in a window yet, as an image by reference.

## Closing

The close button, `Hob.Windows.close/3` and `close_window/2` from another window all ask
`handle_close/1`. A window that closes itself, and `close(windows, name, force: true)`, don't.
`terminate/2` then has 5 seconds, also when the app stops; `:close_timeout` changes that.
Opening the same name waits until it is done, so this replaces a window:
`socket |> close_window(:note) |> open_window(:note, ...)`.

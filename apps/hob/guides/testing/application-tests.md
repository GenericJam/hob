# Application tests

Renderer-independent tests prove Elixir application behavior without compiling
or loading GPUI. They are the default for state transitions, callbacks,
validation, snapshots, topology, event policy, and supervised integration.

An app of `Hob.Window`s and one of `Hob.View`s are tested with the same `use Hob.Test` and mostly the
same helpers. The first part of this guide is for windows, the second for views.

## Test a window

Take this window:

```elixir
defmodule MyApp.Counter do
  use Hob.Window

  alias Hob.Socket

  @impl Hob.Window
  def mount(args, _session, socket) do
    {:ok, Socket.assign(socket, count: Map.get(args, :count, 0), name: "", saved: nil)}
  end

  @impl Hob.Window
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-2 p-4">
      <text id="count">Count: {@count}</text>
      <Hob.UI.button id="add" label="Add" on_click={:add} />
      <Hob.UI.input id="name" label="Name" value={@name} on_change={:name} />
      <Hob.UI.button id="save" label="Save" disabled={@name == ""} on_click={:save} />
    </div>
    """
  end

  @impl Hob.Window
  def handle_info({:click, :add, %{modifiers: [:shift]}}, socket),
    do: {:noreply, Socket.update(socket, :count, &(&1 + 10))}

  def handle_info({:click, :add, _info}, socket),
    do: {:noreply, Socket.update(socket, :count, &(&1 + 1))}

  def handle_info({:change, :name, name}, socket),
    do: {:noreply, Socket.assign(socket, :name, name)}

  def handle_info({:click, :save, _info}, socket) do
    name = socket.assigns.name
    {:noreply, Socket.start_async(socket, :save, fn -> String.upcase(name) end)}
  end

  def handle_info(:reset, socket), do: {:noreply, Socket.assign(socket, :count, 0)}

  @impl Hob.Window
  def handle_async(:save, {:ok, saved}, socket),
    do: {:noreply, Socket.assign(socket, :saved, saved)}

  @impl Hob.Window
  def handle_close(%{assigns: %{name: ""}} = socket), do: {:close, socket}
  def handle_close(socket), do: {:stay, socket}
end
```

This is a test of it:

```elixir
defmodule MyApp.CounterTest do
  use Hob.Test, async: true

  test "adds" do
    window = open_window!(MyApp.Counter, %{count: 1})

    click(window, :add)
    assert assigns(window).count == 2
    assert text(window) =~ "Count: 2"

    window |> click(:add, modifiers: [:shift]) |> send_view(:reset)
    assert assigns(window).count == 0
  end

  test "saves the name, and stays open while there is one" do
    window = open_window!(MyApp.Counter)
    assert find!(window, id: "save").attrs.disabled

    window |> change(:name, "Ada") |> click(:save) |> await_async()
    assert assigns(window).saved == "ADA"

    assert close_window(window) == :open
    change(window, :name, "")
    assert close_window(window) == :closed
  end
end
```

`open_window!/3` runs the real thing: a `Hob.Windows`, and a process for the window. Only the screen
is missing. `Hob.Test.Native` stands there, so nothing native is built or loaded.

| Helper | What it does |
|---|---|
| `open_window!(module, args, opts)` | Opens a window; `args`, a map, go to `mount/3`, and `:session` and `:title` are options |
| `click(window, tag)`, `change(window, tag, value)`, `submit(window, tag, text)` | What `on_click={tag}`, `on_change={tag}` and `on_submit={tag}` send. Menu items and shortcuts are clicked by their tag too |
| `click(window, text: "Save")`, `change(window, [id: "name"], "Ada")` | The same, with the element named as a person or the template would |
| `text(window)`, `text(window, id: "status")` | The words in the window, or those of one element |
| `has_element?(window, id: "status", text: "Saved")` | Whether that is on the screen |
| `find!(window, id: "save")`, `find/2`, `all/2` | The element itself, for its `attrs` |
| `press_shortcut(window, "primary-s")` | Presses a shortcut, of `shortcuts/1` or of a menu item |
| `dispatch(window, {:change, tag, value})` | Any event an element sends, in the shape `handle_info/2` gets |
| `send_view(window, message)` | An ordinary message, as from a timer or `Phoenix.PubSub` |
| `assigns(window)`, `tree(window)` | The state, and all the elements |
| `await_async(window)` | Waits until the tasks of `start_async/4` have ended, also those that outlive a closed window |
| `ended_tasks(window)` | The names of the tasks that were cut off as the window closed. One that writes needs `on_close: :finish` |
| `await_window(window, &(&1.count > 2))` | Waits for something another process causes |
| `close_window(window)` | The close button: `:closed`, or `:open` if `handle_close/1` refused |
| `focused(window)` | The element `focus/2` gave the focus |
| `answer_dialog(window, tag, {:ok, paths})` | What the user does in the dialog of `open_files/3`, `open_folders/3` or `save_file/3`; also `:cancelled` |
| `opened(window)` | What `open_url/3`, `open_file/3` and `show_file/3` handed to the system, as `{:open_url, url}`. In a test nothing opens |
| `fail_open(window, tag, "no program")` | Has the system fail at the next one with that tag |
| `announced(window)` | What `announce/3` had screen readers say |
| `quit_app(window)` | Quit in the menus: `:quit`, or `:open` if a window refused; with `by: :system` the end of the session |
| `window!(window, name)` | Another window of the app, such as one a click has opened |

What to know:

- **The helpers wait.** Each returns once the window has handled what it was sent and rendered. You
  need no `Process.sleep/1`. What a task or another process does later has to be waited for, with
  `await_async/2` or `await_window/3`.
- **The tag must be there.** `click(window, :sav)` raises, and lists the tags the window has. So does a
  click on something that is disabled.
- **An element has one kind of name, in every helper: keywords.** `id:`, `type:` and any other attribute are as
  in the template, without `class:` and `options:`. `type:` is `:button` for a `<button>` and `:ui_button` for
  a `<UI.button>`. A name or a value that no element can have raises: `refute has_element?(window, txt: "Saved")`
  would pass whatever is there.
- **`text:` is what an element says on the screen**: its label, the text in it, the labels of tabs and of the
  chosen option, a line of code. It is a part of that, or a regex. Not what was typed into a field: that is
  `value:`. Nor the text of a tooltip.
  `click/3`, `change/3` and `submit/3` mean only elements with that event, so `click(window, text: "Buy milk")`
  clicks the row with that text if the row has the `on_click`. If only a field or a tab has
  the text, or a checkbox in such a row, the helper raises and names `change/3`.
- **If several fit, the helper raises and lists them,** and if none does, those that come near. An element that says
  exactly the text is meant before those that say more. So `text: "Save"` is the button "Save" and not
  "Save as", but if "Save" is gone, it is "Save as": `text: ~r/^Save$/` is never that. Two keywords narrow it, as
  in `click(window, id: "delete-2", text: "Delete")`. There are no CSS selectors.
- **What is shut can't be read or clicked**: the content of a closed dialog, popover or menu, a folded
  part of an accordion, a sidebar that is away, anything `hidden`. `text/1` leaves it out, and a click
  in it raises and says what is closed. So open it first, as a person would. `tree/1` still has it.
  What the pointer makes visible, as with `invisible group-hover:visible`, isn't text, and can be
  clicked. `has_element?/2` and `text:` count that too, and
  nothing that is shut. `find!(window, id: "ask")` finds that as well.
- **Behind an open dialog the window's shortcuts and menu items rest,** as on the screen, unless they have
  `in_dialog: true`. `press_shortcut/2` and `click/3` raise for them.
- **An event must be one the element sends.** `dispatch(window, {:keydown, :find, "k"})` raises and says
  that it is `%{key: "k"}`. A choice must be offered and enabled, a row must be there, and a checkbox
  only changes to what it isn't. `select` in a menu also sends the `{:change, tag, false}` with which
  the menu closes.
- **A callback that raises fails the test,** with its own exception and line. So does an event that no
  clause of `handle_info/2` takes, a wrong return value and a tree that can't be drawn. In the app the
  window logs these and keeps its state. To test that, use `assert_raise`, and then `assigns(window)`.
  If a window fails while no helper waits for it, the next helper raises. So end a test with a look,
  such as `assigns(window)`: after the last helper nobody would notice. `terminate/2` counts too, but
  only when the test closes the window with `close_window/1`.
- **A list isn't asked for its rows.** On a screen a list with `on_range` sends that event as soon as it
  is open, for the rows that fit. Here you send it: `range(window, :rows, 0, 20)`.
- **A picture is in the tree as you gave it.** `tree/1` has the `Hob.Picture` or `Hob.ResourceRef` of an
  `<img raster={@page} />` in `attrs.raster`, to compare with yours. Making a picture needs `hob_native`.
  Whether a stream of that name is open isn't checked here: on a screen there would be a grey box.
- **The text size is 1**, whatever the machine has. `Hob.Windows.set_ui_scale(window.windows, 1.5)` changes
  it, and each window hears `{:window, :ui_scale, 1.5}`. It is drawn larger only in a real window, and not
  by `use Hob.Test, native: ...`.
- **Tests can run at the same time**: each has a `Hob.Windows` of its own.
- **A name of your own.** If a helper clashes with a function of your test, leave it out:
  `use Hob.Test, async: true, except: [text: 1]`.
- **Where elements are isn't known here**, nor what is scrolled away or behind something else. That is for
  [the same window drawn by GPUI](native-tests.html).

### Several windows

```elixir
window = open_window!(MyApp.Library)
note = window |> click({:open, 7}) |> window!("note 7")
other = open_window!(MyApp.Settings, %{}, in: window, name: :settings)
```

`:in` opens a window beside another, in the same `Hob.Windows`.

### An app that starts its own windows

`mix test` starts the app, and its windows too. The configuration gives them the native side for tests,
where `MyApp.Windows` is the module with `use Hob.Windows`:

```elixir
# config/config.exs
if config_env() == :test do
  config :my_app, MyApp.Windows, native: Hob.Test.Native
end
```

Then `window!(MyApp.Windows, :main)` is the app's own window. Such tests share it, so they
can't be `async: true`.

### If you know `Phoenix.LiveViewTest`

| `Phoenix.LiveViewTest` | Here |
|---|---|
| `{:ok, view, html} = live(conn, "/")` | `window = open_window!(MyApp.Main)`: the window alone, without `:ok` |
| `view \|> element("#add") \|> render_click()` | `click(window, id: "add")` |
| `view \|> element("button", "Add") \|> render_click()` | `click(window, text: "Add")` |
| `render_click(view, "add")` | `click(window, :add)` |
| `view \|> form("#new", task: %{title: "Milk"}) \|> render_change()` | `change(window, [id: "title"], "Milk")`, a field at a time |
| `view \|> form("#new", …) \|> render_submit()` | `submit(window, [id: "title"], "Milk")`, which is Enter in the field |
| `render_keydown(view, "key", %{"key" => "k"})` | `dispatch(window, {:keydown, :key, %{key: "k"}})`; for a shortcut `press_shortcut(window, "primary-k")` |
| `render(view) =~ "Saved"` | `text(window) =~ "Saved"` |
| `view \|> element("#status") \|> render()` | `text(window, id: "status")`; its attributes are in `find!(window, id: "status").attrs` |
| `has_element?(view, "#status", "Saved")` | `has_element?(window, id: "status", text: "Saved")` |
| `render_async(view)` | `await_async(window)` |
| `send(view.pid, :tick)` and `render(view)` | `send_view(window, :tick)` |
| – | `assigns(window)`: the state can be read directly |

The helpers return the window and not its HTML, so they can be piped. In a test with `use Hob.Test` the
words on the left raise and name those on the right. If the test module has a helper of its own with such a name,
or imports one, that one is called. With an `import` inside a `test` or `describe`, leave hob's out:
`use Hob.Test, except: [element: 2]`.

## Test an application of views

Use asynchronous ExUnit where the application under test permits it:

```elixir
defmodule MyApp.FocusTimerTest do
  use Hob.Test, async: true

  test "starts and receives OTP ticks" do
    runtime = start_runtime!(WithViews.FocusTimer.App, args: %{seconds: 2})

    click(runtime, "start")
    send_view(runtime, :tick)

    assert %{remaining: 1, status: :running} = assigns(runtime)
  end
end
```

`start_runtime!/2` starts a supervised `Hob.Runtime` backed by
`Hob.Test.Display`. Events pass through the same runtime polling and session
dispatch boundaries used by a real display.

## Render and query views

Render a view directly when runtime behavior is not needed:

```elixir
tree = render(MyApp.ProfileView, name: "Ada", editing: false)
assert %Hob.Element{type: :ui_input} = find!(tree, id: "name")
assert [_button] = all(tree, type: :ui_button)
```

Runtime helpers expose snapshots, selected windows, assigns, and rendered trees:

```elixir
snapshot = snapshot(runtime)
window = window_snapshot(snapshot, "Settings")
assigns = assigns(runtime)
tree = tree(runtime)
```

`render/2` returns the original `%Hob.Element{}` tree, while `tree/2` returns
the snapshot-encoded map sent across display boundaries. `find/2`, `find!/2`,
and `all/2` intentionally query either representation; pattern matches should
use the corresponding struct or map shape.

## Dispatch semantic events

Use the helper matching the component contract:

```elixir
click(runtime, "save")
command(runtime, "reload_repository")
change(runtime, "name_changed", "Ada")
submit(runtime, "save", "Ada")
select(runtime, "language_changed", "elixir")
search(runtime, "framework_searched", "live")
change(runtime, "notifications_changed", true)
change(runtime, "details_changed", ["account"])
change(runtime, "volume_changed", 75.0)
release(runtime, "volume_released", 75.0)
change(runtime, "dialog_open_changed", true)
file_select(runtime, "source_selected", "fixture.png", encoded_png)
file_cancel(runtime, "source_selected")
range(runtime, "records_range", 1_000, 1_048)
```

All helpers return the resulting snapshot. `dispatch/2` remains available for a
custom explicit typed event:

```elixir
dispatch(runtime, %{
  type: :select,
  window_id: 1,
  event: "file_menu_selected",
  value: "new"
})
```

Every routed event requires a positive `window_id`, a non-empty `event` name,
and the value shape required by its `type`; a missing `type` never defaults to
`:click`. Convenience helpers construct those fields for tests.

`send_view/3` delivers an OTP message through `Hob.Runtime.send_view/3`, making
background-process behavior deterministic without running timers in a test.

## What this layer proves

Application tests should own:

- `mount/1`, `handle_event/3`, `handle_info/2`, and window callback behavior, of a view and of a
  `Hob.Window`;
- controlled assigns and authoritative rerenders;
- schema, template, and payload validation;
- snapshot topology and dynamic windows;
- source-backed range and selection policy;
- remote protocol, reconnection, and synchronization policy;
- text-buffer transactions that do not require a mounted native surface.

They do not prove where GPUI laid out an element, whether native focus moved,
whether a key reached a component, or whether the operating system completed a
clipboard or IME operation. Use [Deterministic native tests](native-tests.html)
or [Desktop E2E and visual evidence](desktop-e2e.html) for those facts.

## Repository test layout

The repository separates tests by purpose:

- `test/hob/` contains focused units, deterministic view-state tests,
  schema/template tests, and deterministic native interaction tests;
- `test/integration/hob/examples/` contains example source processes,
  Logger/ETS/filesystem work, cancellation, and other cross-process flows;
- `test/integration/` contains remaining runtime, transport, and remote flows;
- `apps/hob_native/test/e2e/` contains real native-window tests;
- `test/support/` contains reusable displays and native drivers.

Run focused renderer-independent layers with:

```bash
mix test test/hob test/hob_test.exs
mix test test/integration
```

Tests under `test/hob/test/native/` are selected by the dedicated native-test
Mix target and are not part of the ordinary renderer-independent command.

# hob

**Desktop apps in Elixir, for Linux, macOS and Windows.** hob is the desktop sibling of
[mob](https://github.com/GenericJam/mob). The BEAM runs inside your app, each window is a
process, and [GPUI](https://www.gpui.rs), the Rust toolkit behind the Zed editor, draws it.

## Status

**hob can be tried, and isn't finished.** Its windows run on Linux, macOS and Windows, and the tests
run on all three for each change. Names can still change before 0.1.0.

**`Hob.Window` isn't on Hex yet.** The version there, 0.1.0-rc.1, has the older `Hob.Application`, `Hob.View`
and `Hob.Runtime`, which stay as they are. To see the windows described here, take this repository, run
`mix setup` and then `mix run apps/hob/examples/two_windows/run.exs`.

| | |
| --- | --- |
| **Works** | A process for each window (`Hob.Window`), layout, text, controls, tables and trees, pictures and live video. Menus, shortcuts, the system's file dialogs, windows that open where they were and are light or dark as the system is, and Quit that asks each window. Tests without a screen (`Hob.Test`), an inspector agents can drive, recorded test flows |
| **Works, but hasn't been tried enough** | A database that updates itself and settings (`Hob.Storage`, `Hob.Settings`): tested on all three systems, by hand on Linux only. Screen readers in the new menus and dialogs, Wayland, and two displays of different scale on Windows |
| **Written in Elixir, not yet shown by anything native** | Back and forward, plugins, and regions drawn by a Python program |
| **Being built** | How an app ends with its last window, a window that hangs, and the rest described below |

The docs of `Hob.Native.GPUI` say what the windows still lack. hob began as a fork of
[elixir-crab/gpui](https://github.com/elixir-crab/gpui), with its full history; an app that uses the fork
is moved with [Porting an app from the GPUI fork](docs/porting-from-gpui.md). Start with
[the documentation](apps/hob/guides/documentation.md). The plan is in
[the roadmap](https://github.com/GenericJam/hob/issues/1), and the reasons behind it in
[`decisions/`](decisions/README.md).

## A window

To make a window of your own, start with [Your first window](apps/hob/README.md#your-first-window).

```elixir
defmodule Notes.EditorWindow do
  use Hob.Window, title: "Notes", size: {600, 400}

  import Hob.Menu, only: [item: 3]
  import Hob.UI

  def mount(%{note: note}, _session, socket) do
    {:ok, assign(socket, note: note, changed?: false)}
  end

  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-4 p-4">
      <text class="text-xl">{@note.title}</text>
      <.input id="body" label="Note" value={@note.body} on_change={:body} />
      <div class="flex">
        <.button id="save" disabled={not @changed?} on_click={:save}>Save</.button>
      </div>
    </div>
    """
  end

  def menus(assigns) do
    [
      {"File", [item("Save", :save, key: "primary-s", disabled: not assigns.changed?)]},
      :edit,
      :window
    ]
  end

  def handle_info({:change, :body, body}, socket) do
    {:noreply, assign(socket, note: %{socket.assigns.note | body: body}, changed?: true)}
  end

  def handle_info({:click, :save, _info}, socket) do
    {:noreply, assign(socket, note: Notes.save!(socket.assigns.note), changed?: false)}
  end
end
```

The button and the menu item both send `{:click, :save, info}`, so one clause handles both.
`info` has the keys held, such as Shift. The menu item greys out when there is nothing to save,
because it is described from the same assigns as the rest of the window.

## What it will feel like

- **A window is a process.** It has its own state and mailbox. A slow handler in one window
  doesn't hold up another, and a crash in one leaves the others alone.
- **Everything arrives as a message.** Clicks, typing, menu commands, dropped files, a change
  to dark mode and your own PubSub messages all come to `handle_info/2`.
- **Desktop words.** Windows, panes, menus and shortcuts, not pages and routes. Back and
  forward are there when an app wants them, for a window or for each pane.
- **GPUI's words for drawing.** `<div>`, `<text>` and Tailwind-style classes, as GPUI itself
  describes layout. There is no browser, DOM or CSS underneath.
- **The system does what the system is for.** File dialogs, the clipboard, notifications, the
  tray, password storage and the Mac menu bar are the real ones.
- **Data has a home.** Every new app starts with Ecto and SQLite, a database in the right
  folder for the system, and migrations that run at start.
- **Plugins.** `hob_*` packages add system services, or fill a region of a window themselves,
  from Python, a 3D engine or a video decoder.
- **Agents can use it.** A coding agent can read a running window as text, click, type, check
  what happened and record it as a test.

## Three repositories

| Repository | What it is |
| --- | --- |
| **hob** | The library an app is built on and ships with |
| [hob_dev](https://github.com/GenericJam/hob_dev) | Development tools: run, inspect and test an app, on this machine or on others |
| [hob_new](https://github.com/GenericJam/hob_new) | The generator behind `mix hob.new` |

## The order of work

1. Clear and freeze the fork.
2. Rename it to hob.
3. Move to the official Rust GPUI crates, then check typing, screen readers, mixed displays and
   Wayland by hand on every system. This is the point to reconsider GPUI, before more is built
   on it.
4. Build the core described above: a process for each window, with events pushed to it.
5. Develop on one machine, run on all three systems.
6. From `mix hob.new` to an installer.
7. Prove plugins with two real ones.
8. Publish 0.1.

## Working on hob

```bash
mix setup
mix ci
```

`mix ci` needs Rust and the system's build tools; `mix hob.doctor` says what is missing. The
tests that run a Python program are left out without Python 3, which the doctor doesn't check.
Read [AGENTS.md](AGENTS.md) before changing anything: it has the rules, for people and agents
alike.

## Thanks

hob exists because of [Danila Poyarkov](https://github.com/dannote)'s GPUI for Elixir, which it
is built from, and of the work of the [GPUI](https://github.com/zed-industries/gpui) and
[gpui-component](https://github.com/longbridge/gpui-component) authors.

## Licence

MIT. The Rust GPUI crates in `apps/hob_native/native/compat` keep their own licences, mostly
Apache-2.0; each folder has its licence file. What else an app made with hob ships, with the
licences, is in
[THIRD_PARTY_NOTICES.md](apps/hob_native/priv/THIRD_PARTY_NOTICES.md).

# Menus

A window describes its menus in `menus/1` from its assigns, as `render/1` describes its contents.
Each window has its own. On Windows and Linux they are a bar at the top of the window; on a Mac the
system's menu bar shows those of the window that has the focus. An app on `Hob.Runtime` still sets its menus with
`Hob.Display.Native.set_menus/2`.

```elixir
import Hob.Menu, only: [item: 2, item: 3, submenu: 2, separator: 0]

def menus(assigns) do
  [
    {"File",
     [
       item("Save", :save, key: "primary-s", disabled: not assigns.dirty),
       item("Save Automatically", :auto_save, checked: assigns.auto_save),
       separator(),
       submenu("Export", [item("PDF…", {:export, :pdf}), item("CSV…", {:export, :csv})])
     ]},
    :edit,
    :window,
    :help
  ]
end
```

Choosing an item, or pressing its shortcut, sends `{:click, tag, info}`, like a button:
`handle_info({:click, :save, _info}, socket)`. `info` has the keys held, `%{modifiers: []}` for none
and for a shortcut. A shortcut without a menu item goes in `shortcuts/1`
([Commands and keyboard shortcuts](commands-and-shortcuts.md)).
A tag is an atom, a number, bytes (a string, or a path that isn't UTF-8), or a tuple of those.

Items take `:key`, `:checked`, `:disabled`, `:icon`, `:letter`, `:os_action`, `:in_dialog` and
`:repeat`; submenus take `:disabled`, `:icon` and `:letter`. `[]` means no menu bar; a Mac still shows the app menu.

`icon: "trash"` is an icon of `Hob.Icon` before the label, and `icon: Hob.Icon.from_file("priv/icons/logo.svg")`
one of the app's own. The names are looked up while the app runs, and a wrong one leaves the item without an
icon; `Hob.Menu.validate/2` in a test finds it, with the nearest. On Windows and Linux a checked item shows its
tick in the icon's place.

While a dialog is open in the window, items that send a click are grey, unless they have
`in_dialog: true` ([Commands and keyboard shortcuts](commands-and-shortcuts.md)). An item that the window
disables or removes while its menu is open does nothing when it is chosen.

## What hob adds

Leave out About, Settings, Quit and Close. They live in different places, and hob puts them there:

| | macOS | Windows | Linux |
| --- | --- | --- | --- |
| About | app menu | end of Help | end of Help |
| Settings (with `settings: true`) | app menu, ⌘, | File, Ctrl+, | Edit, "Preferences", Ctrl+, |
| Quit | app menu, ⌘Q | end of File, "Exit" | end of File, Ctrl+Q |
| Close (with `:window`) | File, ⌘W | File, Ctrl+W | File, Ctrl+W |
| Redo (in `:edit`) | ⇧⌘Z | Ctrl+Y | Ctrl+Shift+Z |

The Mac app menu also has Services and the Hide items. File and Help are made on Windows and Linux
when you have none. Add to a standard menu with `{:edit, [item("Find…", :find, key: "primary-f")]}`,
and the same for `:window` and `:help`.

About, Settings and the first item of `:help` only send a click, with the tags `:about`,
`:settings` and `:help`. The window has to handle them; until it does, choosing one does nothing but
warn in development:

```elixir
def handle_info({:click, :about, _info}, socket) do
  {:noreply, open_window(socket, :about, MyApp.AboutWindow)}
end
```

The others work by themselves. The items of Edit act on the text field that has the focus; if none has,
the window hears a click with `:copy`, `:paste` and so on, for a selection of its own. Close asks the
window through `handle_close/1`, and Quit asks every window before it stops the app
(`Hob.Windows.quit/1`).

On Windows and Linux Alt goes to the bar, Alt with a letter opens a menu, and a letter chooses in it.
The arrow that points at a submenu goes into it: Left, when there was only room on the left.

To name one of these in another language, or put it elsewhere, write an item with the tag `:about`,
`:settings`, `:quit` or `:close_window`. Yours is used instead, with the usual shortcut unless you
give `key:`. `key: [other: nil]` means none; `key: nil` keeps the usual one. On a Mac the first three
still move to the app menu. hob finds File, Edit and Help by their English names: with other names,
write those items yourself or you get an extra menu.

## Shortcuts

`"primary-shift-s"`: modifiers in the order `primary`, `ctrl`, `alt`, `shift`, then a key.
`primary` is Command on a Mac and Ctrl elsewhere. A key is one ASCII character, `f1` to `f12`, or
one of `up down left right home end pageup pagedown delete backspace insert space enter escape tab`.

Systems differ, so an item can have a shortcut for each. A system left out has none:

```elixir
item("Back", :back, key: [macos: "primary-[", other: "alt-left"])
```

These can't work, or would take something from the user:

- a shortcut two items share, hob's own included: `"primary-h"` is Hide on a Mac;
- the editing keys of a text field (Ctrl or ⌘ with Z, X, C, V, A and Redo's), unless the item has
  the matching `os_action:`;
- `shift` with a digit or sign. The system reports the character it types, so write `"primary-!"`;
- `primary` with `ctrl` on Windows and Linux (one key), and `alt` with only a character on a Mac;
- keys the system acts on first, such as Alt+F4 or ⌘Space, and Tab alone.

Avoid Ctrl+Alt with a character on Windows: many keyboards type characters that way. A shortcut can
be free on your system and taken on another, so test all three:

```elixir
test "the menus are right on every system" do
  menus = MyApp.MainWindow.menus(%{dirty: false, auto_save: true})
  assert Hob.Menu.validate(menus, app_name: "Notes", settings: true) == :ok
end
```

## Labels and Alt letters

A label is shown as you write it, so a file name can go straight in. No character has a meaning of
its own, `&` included.

On Windows and Linux every entry gets a letter from its label that chooses it with Alt, unique in
its menu, while there are letters left. To choose one yourself:

```elixir
item("Save As…", :save_as, letter: "a")
{"File", [...], letter: "f"}
```

A letter that isn't in the label is added in brackets, never on a Mac. Japanese labels need this,
since a letter that takes an input method to type can't be used: `item("開く…", :open, letter: "o")`
is shown as `開く(O)…`, and without `:letter` it has none.

## The form for the native side

`Hob.Windows` calls `Hob.Menu.normalize/2` whenever the description changes, and logs each problem
once, in development. Give it the app's name, which About and a Mac's app menu show:

```elixir
{Hob.Windows, native: Hob.Native.GPUI, app_name: "Notes"}
```

For the Settings item, or another option, give it the function to read menus with. It is called only
when the description changes, so its answer must depend on nothing else:

```elixir
read_menus: &Hob.Menu.normalize(&1, app_name: "Notes", settings: true)
```

`normalize/2` always gives menus, and leaves out only what can't be shown or can't work. A problem is a place and a kind, such
as `{[0, 2], :no_label}` for the third entry of your first menu. It never quotes a label, which can
be the name of somebody's file. `Hob.Menu.explain/1` says what a kind means.

`Hob.Menu.lookup_path(normal, [0, 3, 1])` gives the tag of an item by its place, separators counted,
and `Hob.Menu.lookup_shortcut(normal, "primary-s")` that of an enabled item by its shortcut. Menus
change, so use the list the user was looking at.

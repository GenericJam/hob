# Where the standard menu items live, and what happens to a menu that is wrong

- Date: 2026-12-30
- Status: accepted; the Elixir half is built, nothing draws the menus yet
- Source: `2026-12-30-menus-are-described.md`, which leaves both open

## Context

One description of the menus has to come out right on three systems. They keep About, Settings
and Quit in different places, and their standard shortcuts differ, so a description can be fine
where it was written and wrong elsewhere.

Menus also hold text the author never saw, such as the names in Open Recent. A first version
refused a description with anything wrong in it, so one file called "Q&A for R&D.pdf" would have
cost the user the whole menu bar, Quit and Copy included.

## Decision

**A user never loses the menu bar because of one item.** `normalize/2` always gives menus. It makes
a label showable, leaves out only the item or only the shortcut that can't work, and returns the
problems beside the menus. The window logs each problem once. `validate/2` stays strict, checks all
three systems from any of them, and is for tests.

**A problem at run time is a place and a kind,** `{[0, 2], :no_label}`, never text from the
description. It goes to a log, and a label can be the name of somebody's file. `validate/2` quotes
what it finds in full sentences, because it runs in the author's own test. `Hob.Menu.explain/1`
gives a fixed sentence for each kind.

**A shortcut can be given for each system:** `key: [macos: "primary-[", other: "alt-left"]`. It is
a plain keyword list, so descriptions still compare with `===`, and one description holds what all
three systems need. That is why `validate/2` can check them all. Choosing in `menus/1` with an `if`
was turned down: then a test on one system never sees the others. A system left out has no shortcut.

**Where the items are:**

| | Choice | Source |
| --- | --- | --- |
| macOS | About, Settings…, Services, Hide, Quit in the app menu | Apple [1] |
| Close | In File on all three, Ctrl+W or ⌘W, when the window has a Window menu | Apple [1], Microsoft [2], KDE [5], GNOME 2 [6] |
| Windows | Exit ends File and **shows no shortcut** | Microsoft [2]: "shortcut usually not given" |
| Windows | Settings, without "…", in File | hob's own, see below |
| Linux | Preferences, without "…", ends Edit; Contents (F1) starts Help | GNOME 2 [6] |
| Linux | Quit ends File, Ctrl+Q | KDE [5], GNOME [4] |
| Windows, Linux | About ends Help | Microsoft [2], KDE [5], GNOME 2 [6] |
| Letters | t Cut, c Copy, a Select All, x Exit and Maximize, n Minimize | Microsoft [3] |
| No bar | `[]` gives none on Windows and Linux; a Mac keeps the app menu | Microsoft [2]: consider none with three or fewer menus |

- **Settings on Windows** goes against [2], which wants "Options" in a Tools menu. That page is
  marked as written for Windows 7. A Tools menu with one item is what the same page advises against,
  and newer Windows apps say Settings (from experience; no page was found for it). The part on "…"
  is followed.
- **"Select All"** keeps capitals on Windows, where [2] wants "Select all". The app's own labels are
  the same on every system, and the page allows capitals so as not to mix the two styles.
- **Close goes after the app's own items in File.** Apple and Microsoft list it before Save, but hob
  can't tell which item is Save. An app that minds writes its own `:close_window` item there.
- GNOME today puts these items in a button's menu, not in a bar. Hence the older guide.

**Shortcuts left out:** one on two items (the first in the bar keeps it), a text field's editing
keys, Shift with a digit or sign, Option with a character on a Mac, Tab alone, and the keys each
system acts on itself, from [4], [7], [8] and [9]. Ctrl+Alt on Windows is only advised against in
the guide: [3] says not to use it, but it works on many keyboards.

An author's item tagged `:about`, `:settings`, `:quit` or `:close_window` replaces hob's, with the
usual shortcut. This is how an app in another language names them. If another item has that
shortcut it is a clash like any other; `key: [other: nil]` says that none is wanted.
`{:edit, items}` adds to a standard menu.

**`&` in a label is an ordinary character.** Text from outside, such as a file name, must never
change on its way to the screen. In the usual `&File` notation `Q&A.pdf` is shown as `QA.pdf`, and
nothing can tell that it is wrong. Two earlier versions had that notation, with a function to wrap
outside text in; the second also raised on a Mac for labels such as `R & (&D)開発`. So:

- labels are shown as written, and hob finds the letters for Alt;
- an author who wants a certain one says so with an option, `letter: "a"`, and for a menu
  `{"File", items, letter: "f"}`, the same option in the same place: last;
- a letter that isn't in the label is added off macOS, `開く(O)…`, as Japanese programs do.

The normal form has the letter and its byte offset beside the label, so the native side reads no
notation either. Turned down: the function to wrap outside text, because forgetting it can't be
noticed.

**A menu item sends `{:click, tag, info}`,** as a button does
([hob#18](https://github.com/GenericJam/hob/issues/18)). `2026-12-30-menus-are-described.md` still
says `{:click, tag}`.

**A tag may hold any bytes,** not only text. On Linux a file's path need not be UTF-8, and a file must
not be missing from Open Recent because of its name. The native side has to hand tags back as they
were, or report an item's place instead.

## Consequences

- `&File` from other toolkits, or from an agent's habit, is shown with its `&`. It is visible at
  once, unlike a missing one.
- A wrong menu can ship unnoticed if nobody reads the log or writes the test.
- Standard items are in English. File, Edit and Help are found by those names.

## Sources, read on 2026-12-30

1. https://developer.apple.com/design/human-interface-guidelines/the-menu-bar
2. https://learn.microsoft.com/en-us/windows/win32/uxguide/cmd-menus
3. https://learn.microsoft.com/en-us/windows/win32/uxguide/inter-keyboard
4. https://developer.gnome.org/hig/reference/keyboard.html
5. https://docs.kde.org/stable_kf6/en/khelpcenter/fundamentals/menus.html
6. https://bluesabre.github.io/gnome-2-hig-book/menus-standard.html (GNOME HIG 2.2.1, archived)
7. https://developer.apple.com/design/human-interface-guidelines/keyboards
8. https://support.apple.com/en-us/102650
9. https://support.microsoft.com/en-us/accessibility/windows/keyboard-shortcuts-in-windows

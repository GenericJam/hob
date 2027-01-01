# Shortcuts are described, as menus are

- Date: 2026-12-31
- Status: accepted; built
- Source: hob#62, row 3; what CaraFile and CaraScan bind today

## Context

An app on `Hob.Runtime` declares its shortcuts once, beside the window. CaraFile then has to ignore
twelve keys that only mean something while its clean-up questions are on the screen. A
`Hob.Window` describes its contents and its menus from its assigns, so shortcuts fit the same way.

## Decision

- **A window describes its shortcuts in `shortcuts/1`, from the assigns,** as `{key, tag}` or
  `{key, tag, options}`. They come and go with the state, and reach the native side in the same step
  as the tree, so a crash or a late call never leaves the wrong ones.
- **Pressing one sends `{:click, tag, info}`,** as a button with that tag does. One clause handles the
  button, the menu item and the key.
- **`info.modifiers` is always `[]`.** The keys of the shortcut aren't held beside it. Otherwise
  Ctrl+O would look like a click with Ctrl held, which means "in a new tab" in many programs.
- **`info` has `repeat: true` when a key is held down** and this isn't the first time. Which keys
  repeat, and the option for it, are those of `Hob.Command`. So is `priority: :window`.
- **A menu item's shortcut needs no entry,** works before menus are drawn, and wins over an entry with
  the same key. What the system or hob does, as Copy and Quit, comes with the menus.
- **A mistake costs one shortcut, never the window,** and is logged once by place and kind, as in
  menus.
- The keys and their rules are those of `Hob.Menu.Shortcut`, with one difference: a window may have
  the keys that edit text, such as Ctrl+C. A text field that has the focus keeps them, and a file
  manager needs them for its files.

- **Which keys edit, the text fields themselves say:** a shortcut leaves a focused field every key
  whose binding moves the caret, selects or changes text on that system, whatever its priority. A
  list of our own missed Ctrl+Left, and Ctrl+K on a Mac. Search, Enter and Escape stay free. The
  same now holds for the commands of `Hob.Runtime`.
- **Ctrl+Alt with a character is allowed on Windows, with a warning.** It is AltGr there. A field that
  has the focus gets the character it types, and elsewhere the shortcut works.

Turned down:

- **An attribute on an element,** such as `on_key`. A key works wherever the focus is, so it would say
  nothing about the element, and two elements could ask for the same key.
- **An event of its own,** `{:key, tag, info}`. Every app would write each handler twice.

## Consequences

- An app can't tell a shortcut from a click on a button with the same tag. If it matters, it gives
  them different tags.
- While a text field has the focus, plain keys are typed and run nothing, as before.
- Not tried on macOS and Windows. There `"primary-!"` depends on how the system reports Shift with a
  digit.

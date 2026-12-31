# Windows follow the user's text size

- Date: 2026-12-31
- Status: accepted
- Source: hob#64; read in CaraFile and CaraScan

## Context

Windows, macOS, GNOME and KDE each have a setting for larger text in all apps. GPUI follows none of them.
Under `Hob.Runtime` a display had an option for it, `ui_scale: :system`, and 1.0 without it. CaraFile
and CaraScan both set it. An app whose author doesn't know of it ignores the setting, and nobody
notices but the people who need it.

## Decision

- **The windows of `Hob.Windows` follow the setting unless the app says otherwise.** Everything in a
  template grows, text and boxes together, so what fits at 100 % fits at 150 % in a window half as
  large again.
- **One scale for all windows of an app.** `Hob.Windows.set_ui_scale/2` sets it, to a number for an
  app with a zoom of its own, or back to `:system`.
- **The native side follows the setting by itself.** `Hob.Windows` only says what it wants. No process
  has to be up for a change to arrive.
- **A window waits for the setting half a second at most.** On Linux it comes from the desktop portal, in
  a few milliseconds. A portal that hangs needed 25 seconds. The window then opens at 100 % and changes
  when the answer comes.
- **A window hears `{:window, :ui_scale, scale}`** and needs no clause for it. Its process sends the
  tree again by itself, because lengths are scaled as a tree is read.

Turned down: 1.0 unless the app asks, as before. It is what a careful author would change first.

## Consequences

- An app tested only at 100 % can meet a window that is too small for its contents. The answer is a
  window that scrolls. `mix hob.inspect text_scale` will show it once the inspector sees these windows.
- Under GNOME's X11 session GPUI's own scale holds the factor already. Only the rest is applied, as
  before.

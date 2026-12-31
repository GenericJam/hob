# Hob documentation

Hob keeps application state and declarative UI policy in Elixir while native
displays interpret immutable snapshots. Choose a path below based on what you
are trying to do.

## Build an application

1. Start with [Your first application](first-application.html).
2. Learn the runtime model in
   [Sessions, snapshots, and displays](sessions-snapshots-and-displays.html).
3. Browse [UI components](components.html),
   [Commands and keyboard shortcuts](commands-and-shortcuts.html), and
   [Overlays and menus](overlays-and-menus.html).
4. Choose the appropriate test tier in
   [Testing Hob applications](overview.html).

## Use framework capabilities

- [Remote displays](remote-displays.html) connects an application session to a
  display in another process or machine.
- [Native builds and deployment](native-builds.html) covers source builds,
  feature sets, and release validation.
- [Editable text surfaces](editable-text.html) explains persistent buffers,
  revisioned edits, submission, geometry, and annotations.
- [Presentation primitives](presentation-primitives.html) explains bounded edge
  fades, frost fallbacks, and custom paint for application authors.
- [Test coverage ownership](coverage-ownership.html) identifies which test tier
  owns each kind of behavior.

## The new window core

Its windows are on the screen, tried on Linux (X11) only, and lack much of what an app needs:

- [Windows and their processes](processes.html): `Hob.Window`, one process for each window.
  `Hob.Native.GPUI` lists what is missing.
- [Events of a window](events.html): `on_click`, `on_submit` and all the others, in one table.
- [Menus](menus.html), described from the window's state. Nothing shows them yet.

These don't need the window core:

- [Back and forward history](history.html), for a window or each pane. It is plain data.
- [Surfaces](surfaces.html): pictures from another program, for `Hob.Stream`.
- [Plugins](plugins.html): packages that add a service or a surface.

[Keeping data](storage.html), a database and settings, needs no window, so an app on `Hob.Runtime`
can use it too.

## Contribute to Hob

These documents describe implementation boundaries rather than the normal
application-authoring workflow:

- [Platform support and development status](platform-support.html)
- [Editable text internals](editable-text-internals.html)
- [Native text projections](text-projections.html)
- [Accessibility](accessibility.html)
- [Transfer payloads](transfers.html)
- [Presentation extension contracts](presentation-contracts.html)
- [Declarative motion decision](declarative-motion.html)
- [Window chrome decision](window-chrome.html)

Before 0.1.0 anything may change. Internal payloads may change directly;
version fields detect mismatched running components rather than promise support
for historical revisions.

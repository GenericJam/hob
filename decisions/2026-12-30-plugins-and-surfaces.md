# Plugins and surfaces

- Date: 2026-12-30
- Status: accepted; `Hob.Plugin` and `Hob.Surface.Program` are built in Elixir. The `<surface>`
  element isn't, and nothing is proven in an app yet (roadmap step 7)
- Source: GenericJam/gpui#150, "Decided" 15, "Ways to fill a surface", step 7

## Context

mob keeps its core small and puts the rest in plugins. hob wants the same, but GPUI is
compiled into hob's Rust binary, which limits what a separate package can add to it.

## Decision

Core holds what most desktop apps need. The rest is `hob_*` packages, with the same function
names and messages as the mob plugin where one exists. There are three kinds:

- **Elixir only:** components and windows built from hob's own.
- **Services:** a package with its own NIF and no drawing.
- **Surfaces:** a package that fills a rectangle in the window, from Python, a 3D engine, a
  video decoder or anything else.

**What stays in core:** new elements that take part in GPUI's own layout and text, such as a
code editor. They have to be compiled into hob's Rust binary.

**A surface describes itself.** One `<surface>` element tells the plugin its size, scale,
visibility and input. Screen readers and the inspector can't see its contents, so the plugin
supplies a label and a readable state.

There are four ways to fill one:

| Way | State |
|---|---|
| Shapes from Elixir (`UI.paint`) | Only rectangles and lines today; to be brought up to mob's `Canvas` |
| Pictures (`GPUI.Stream`) | Works today on all three systems, raw or JPEG, from any process; every frame is copied through main memory |
| An OS view inside the window (`NativeView`, GPUI 0.3.0) | macOS only so far; zed-industries/gpui#407 (open, unreviewed) adds Windows; nothing was found for Linux |
| A shared GPU texture (`paint_surface`) | macOS only |

## Consequences

- Only pictures reach all three systems with outside content today, so the first surface, one
  filled by Python such as a live plot, uses them.
- **Not tried yet:** any plugin at all. Step 7 proves the design with one service and that
  surface, then a 3D scene. Both must install from a package into a new app and work in its
  released build on all three systems.
- The 3D scene uses `NativeView` on macOS. Windows and Linux need a prototype of the
  equivalent.
- Plugins need the window's native handle and a way to run code on the UI thread. Neither is
  public today.

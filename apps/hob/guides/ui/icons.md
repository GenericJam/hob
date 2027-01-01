# Icons

```elixir
import Hob.UI

def render(assigns) do
  ~HOB"""
  <div class="flex items-center gap-2 text-muted-foreground">
    <.icon name="folder" class="size-4" />
    <text>{@count} files</text>
  </div>
  """
end
```

The names are those of [Lucide](https://lucide.dev/icons), all of them. Older names such as `trash-2`, `home` and
`edit` are good too. An app carries only the icons its templates name.

A wrong name is a compile error that says the nearest one: `there is no icon "garbage"; did you mean "trash"
or "trash-off"?`. Names of Heroicons, as in `hero-trash`, aren't taken, for the pictures are others, and the
error says what Lucide calls it.

## Colour and size

An icon has the colour of the text where it is. So it changes with `hover:text-...` on the row around it, and
with the theme. `text-...` on the icon itself gives it another colour, and `hover:` and `group-hover:`
work there as well:

```elixir
<div class="group flex" on_click={:remove}>
  <.icon name="trash" class="size-4 text-muted-foreground group-hover:text-destructive" />
</div>
```

Without a size it is 16 points, as with `size-4`. Its lines get thicker as it gets larger. In a row with too
little room it keeps its size.

## An app's own

```elixir
<.icon file="priv/icons/logo.svg" class="size-6" label="Acme" />
```

The path starts at the app's directory, where its `mix.exs` is. The file is read while the template is compiled, and
the module is compiled again when the file changes. When the app runs it needs the file no more.

An icon is drawn in one colour, so it doesn't matter which one the file has. It may have paths, circles, ellipses,
rectangles, lines and polygons, in groups too. Anything else is a compile error with the element and its line:

```text
priv/icons/logo.svg:7: <linearGradient>: an icon has one colour
```

Files from Inkscape, Illustrator and Figma are read as they are, with these things to see to:

- Turn text into paths.
- A shape without a `fill` is black. Beside another colour that is a second one.
- In Figma take off "Clip content" of the frame.
- In Illustrator save without "Preserve Illustrator Editing Capabilities".

A file has at most 64 KB and
1,000 shapes. For a picture with colours use `img` with a `Hob.Picture`
([Resources and display actions](resources-and-display-actions.html)).

## In controls

```elixir
<.button id="delete" icon="trash" label="Delete" on_click={:delete} />
<.button id="edit" icon="pencil" label="Edit" size="icon" on_click={:edit} />
<.sidebar_item id="files" icon="folder" label="Files" on_click={:files} />
<.tabs id="views" value={@view} on_change={:view}
  options={[%{label: "List", value: "list", icon: "list"}, %{label: "Grid", value: "grid", icon: "layout-grid"}]} />
```

The items of a dropdown menu take `icon` as well: `<:item value="copy" icon="copy">Copy</:item>`.

With `size="icon"` a button shows the icon alone, as a square. It needs its `label` all the same: that is the
tooltip, and what a screen reader says. Without one the compiler refuses it.

The items of a window's menu bar take `icon: "trash"` ([Menus](menus.html)).

The names in `icon=` are checked by the compiler. One in an option of tabs is looked up when it is drawn.

An app's own file goes into a control with `Hob.Icon.from_file/1`, which reads it while the app is compiled:

```elixir
require Hob.Icon

<.button id="about" icon={Hob.Icon.from_file("priv/icons/logo.svg")} label="About" />
```

## A name that changes

`name={@icon}` is looked up when the window is drawn. The first such name reads the whole set, which then takes
some 400 KB. One that isn't there raises in `render/1`. Where the choice is between a few icons, let the template
say them, and the compiler checks each:

```elixir
<.icon :if={@open} name="chevron-down" />
<.icon :else name="chevron-right" />
```

## For screen readers

An icon is decoration, and screen readers aren't told of it: the text beside it says what it means. Where there
is no such text, give it a `label`:

```elixir
<.icon name="circle-check" label="Done" />
```

The accessibility check of the inspector asks that such an icon stands out from its background by 3 to 1.

## In tests

The tree has the name: `find!(tree(window), icon: "trash")`. For an app's own it is the path as it is written.

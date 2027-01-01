# Templates and elements


`Hob.UI` provides controlled Elixir components backed directly by
`gpui-component`. Components build ordinary `%Hob.Element{}` data; the native
display owns GPUI entities, callbacks, focus, and transient interaction state.

The native display renders element trees up to 220 elements deep. It rejects a deeper
tree with `"native_tree_too_deep"`: the runtime logs the rejected update (so
`Hob.Inspector.Log` and the inspector's health show it) and the window keeps showing
the previous frame.

## Aliases and templates

A template stands in the `render/1` of a window:

```elixir
defmodule MyApp.FilesWindow do
  use Hob.Window, title: "Files", size: {420, 320}

  import Hob.UI

  @files [".git", "README.md", "lib", "mix.exs"]

  @impl true
  def mount(_args, socket) do
    {:ok, assign(socket, hidden: false, open: nil)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-4 p-4">
      <.checkbox id="hidden" checked={@hidden} on_change={:hidden}>Hidden files</.checkbox>
      <div class="flex gap-2">
        <.button
          :for={file <- files(@hidden)}
          id={file}
          variant={if(file == @open, do: "primary", else: "secondary")}
          on_click={{:open, file}}
        >
          {file}
        </.button>
      </div>
      <text>{length(files(@hidden))} files</text>
      <text :if={@open} class={["text-sm", @hidden && "text-muted-foreground"]}>{@open} is open</text>
    </div>
    """
  end

  @impl true
  def handle_info({:change, :hidden, hidden}, socket), do: {:noreply, assign(socket, hidden: hidden)}
  def handle_info({:click, {:open, file}, _info}, socket), do: {:noreply, assign(socket, open: file)}

  defp files(true), do: @files
  defp files(false), do: Enum.reject(@files, &String.starts_with?(&1, "."))
end
```

To open it: `Hob.Windows.open(windows, :files, MyApp.FilesWindow)`, as in
[Your first application](first-application.html#a-window).

`import Hob.UI` lets you write `<.button>`. The examples below write `<UI.button>`, after `alias Hob.UI`: an
alias is that of the module the template stands in.

## Assigns

`@name` is `assigns.name`, in every expression of a template:

```elixir
def note(assigns) do
  ~HOB"""
  <div class={@class}>
    <text :for={line <- @lines}>{line}</text>
    <UI.button id="save" label="Save" disabled={not @changed?} on_click={:save} />
  </div>
  """
end
```

- The template needs a variable `assigns`: the argument of `render/1` or of a function
  component, or one set before the template (`assigns = %{name: name}`). Without it `@name` is
  a compile error.
- A name that isn't in the assigns raises `Hob.Template.MissingAssignError`, which lists the
  names that are and suggests the nearest. A component has only what its caller gives it;
  `assigns[:name]` reads one that may be missing.
- `<%= @name %>` between the tags is the same as `{@name}`. Other EEx (`<% %>`, `<%= if ... do %>`)
  is a compile error; use `:if` and `:for`. `<%!-- a comment --%>` draws nothing.
- `@name` can't stand in a pattern. Bind it to a variable before the template.
- As in HEEx, `@name` never reads a module attribute. For a constant, call a function that
  returns it (`defp colours, do: @colours`, and `{colours()}` in the template).

## Classes and other attributes

`class` takes text, or a list of text as in HEEx. `nil` and `false` in it are left out, and lists may be
nested. That goes for every element, control and slot that takes a class:

```elixir
~HOB"""
<div class={["p-4 rounded-md", @selected && "bg-accent", @problem && "border"]}>
  <text :if={@problem}>{@problem}</text>
</div>
"""
```

- Any other value raises. `style=` wins over what a class says, as in HTML.
- An attribute that a lowercase tag or a control of `Hob.UI` doesn't have (`<div colour="red">`) is a compile
  error, which names the nearest one or the tags that have it. So are an event or a slot that a control
  doesn't have, and a missing `id`, `label` or other name it can't be without. There is no `data-*` or `aria-*`: a test
  finds an element by its `id`, accessibility has `accessibility_label` and others, and a value goes
  into the event (`on_click={{:open, @id}}`).
- A value of the wrong shape raises when the element is drawn. An attribute that is `nil` counts as
  not written.
- An `id` is text or an integer: `id={@note.id}` is the text `"5"`, and events and tests have that text.
  The attributes that name an id take either as well: `selected`, `reveal`, `expanded` of an accordion,
  `parent_id`, `scroll_to`, `drag_id`, `selected_column` and `sort_column`.
- Attributes can't be spread (`<div {@rest}>`); it is a compile error.
- Braces are counted in `{...}`, also those inside a string. A single one is written as `\x7B` or `\x7D`:
  `title={"\x7B"}` for `{`. As an attribute in quotes it can stand as it is: `title="{"`.

## Text between the tags

Between the tags go elements, text, numbers and atoms. Turn anything else into text first, as with
`to_string/1`.

- Only `nil` and `""` show nothing. `false` shows "false", as in HEEx, so write `:if` and not `&&`:
  `<text :if={@new}>New</text>`.
- White space in the template follows the rule of HTML. Between two texts it is one space, a line
  break too, and at the ends it is nothing. So a long text can go over several lines. Beside an element
  it is a space only in a `<text>` or a `<span>`; other tags and components lay their children out. Text from an
  expression stays as it is: `{"  indented"}`.
- `&lt;`, `&gt;`, `&amp;`, `&quot;`, `&#39;`, `&apos;` and `&nbsp;` are the characters they stand for, in the
  text of the template and in quoted attributes. Any other `&name;` stays as written, and so does all
  that an expression returns.
- `<!-- a comment -->` draws nothing, as `<%!-- a comment --%>`.

## Conditional and repeated elements

`:if`, `:else` and `:for` work on elements, components and slot entries:

```elixir
~HOB"""
<div class="flex flex-col gap-2">
  <text :if={@problem}>{@problem}</text>
  <UI.button
    :for={file <- @files}
    :key={file.id}
    label={file.name}
    on_click={{:open, file.path}}
  />
  <.empty_state :if={@files == []} />
</div>
"""
```

- `:if={expr}` renders the element only when `expr` is truthy; otherwise it leaves
  nothing in its place.
- `:for={pattern <- enumerable}` renders the element once per item. The pattern can
  destructure (`:for={{name, count} <- counts}`) and its variables are visible in the
  element's attributes and children. An `:if` on the same element filters the items:
  it is evaluated per item, after the `:for`.
  `:for` takes one generator and no filters: write `:for={a <- items} :if={a > 1}`
  rather than `:for={a <- items, a > 1}`.
- `:else` renders the element when the `:if` sibling right before it (blank lines
  aside) renders nothing. `:else :if={expr}` continues the chain, and `:else :for={...}`
  repeats the fallback:

  ```elixir
  <text :if={status == :saving}>Saving…</text>
  <text :else :if={status == :saved}>Saved</text>
  <text :else>Not saved yet</text>
  ```

- `:key={expr}`, with `:for`, gives each repeated element its `id` (converted with
  `to_string/1`), in the place of the `:key` attribute, so the element is the same term
  as one written with `id={to_string(expr)}` there. Native controls are matched across
  renders by id, so keyed items keep their state (focus, scroll position, an open list)
  when the list reorders or when unrelated assigns change.

  Keys must be unique among the items and not `nil`. Where keys are strict, a key that
  is `nil`, or the same as another item's, raises `ArgumentError` naming the template's
  file and line. Keys are strict by default when the app runs under Mix in the `:dev`
  or `:test` environment, so the mistake is loud where it gets fixed; in a release or
  under `MIX_ENV=prod` they are not, so data with a repeated key doesn't take the view
  down. There the render logs one warning per template (file and line) and still shows
  every item:

  - the first item with a key keeps it as its id; each later item with the same key
    gets the first free `key~2`, `key~3`, ... (never another item's key), so no row of
    the data goes missing, ids stay unique, and the same data always gets the same ids;
  - each item whose key is `nil` gets the first free `nil~1`, `nil~2`, ... in item
    order (never another item's key or derived id), so components such as `UI.button`
    and focusable elements, which need an id, render too.

  Set it explicitly with `config :hob, :strict_keys, true` (or `false`).

To repeat or show a group of siblings without wrapping them in an element (which would
change the layout), put them in a `<template>`. It takes only `:if`, `:else` and `:for`,
and its children take its place in the parent:

```elixir
<div class="flex flex-wrap items-center gap-x-1">
  <template :for={{crumb, index} <- Enum.with_index(@crumbs)}>
    <text :if={index > 0}>/</text>
    <UI.button id={"crumb-#{crumb.id}"} label={crumb.name} on_click={{:open, crumb.id}} />
  </template>
</div>
```

They build the same elements as a `for`, or an `if ... else: []`, spliced in with
`{...}`. Misuse is a compile error: `:for` without a
generator, with several or with a filter, `:key` without `:for`, `:key` together with
`id`, `:key` on a slot entry or a `<template>`, `:else` that doesn't follow an `:if`
sibling, attributes other than directives on a `<template>`, a directive given a string
instead of `{expr}`, a repeated directive, and any other `:`-attribute.

## Several elements at the root

A template needs no element around everything:

```elixir
def render(assigns) do
  ~HOB"""
  <.toolbar />
  <div class="flex flex-1 flex-col min-h-0">...</div>
  <UI.Overlay.dialog title="Delete all?" open={@asking} on_change={:asking}>
    <:content>They can't be brought back.</:content>
  </UI.Overlay.dialog>
  """
end
```

What `render/1` returns then stands in one `<div class="flex flex-col">`, one below the other. In a `Hob.Window` that
fills the window, so `flex-1` or `h-full` on one of them takes what the others leave. For a row, or for padding around
everything, write that `<div>` yourself. Text, `{...}`, `:for` and `:if` may stand at the root too.

Those of a function component come into the element around it, as if they were written there. The component returns them
as a list, also if an `:if` among them gives nothing, and an `:else` may follow an `:if`. A `class` given to such a
component goes where the component puts it, and to none of them by itself. In a place for one element, as in a `<layer>`,
several are an error.

## A control without an id

A control of `Hob.UI` that needs an `id` has one from hob if it has an event: `<UI.button label="Add" on_click={:add} />`.
It is made from where the control stands, so it is the same in every picture, whatever its tag is, and it begins
with `\h:`. Editing the template can change it, so nothing should name a control by it: a test uses its `text:` or its tag, and
`focus/2` needs an `id` of yours.

In a `:for`, a `for` or a function component the same lines are drawn several times. There the tag of the event is in the id
too. So put into the tag what the row is, as in `on_click={{:delete, item.id}}`: two with the same tag are an error.
And if the tag changes with the state there, as in `on_click={{:set_open, item.id, !item.open}}`, it is another control after
each click, which has lost the focus. Give it an `id`, as `id={"open-#{item.id}"}`.

Without an event the `id` has to be written.

## Tags and components

Lowercase tags are renderer primitives such as `div`, `text`, `scroll`, and
`img`. They aren't those of HTML: for `<p>`, `<h1>` or `<input>` the compile error says what to write. Native components are always called through `Hob.UI` or
`Hob.UI.Overlay`; internal tags such as `<ui_button>` are rejected at template
compile time instead of bypassing their public builder contracts. Duplicate
attributes and unknown tags are also compile errors.

`<.name>` calls the function `name/1` as Elixir finds it: one of the module's own, private or
not, or an imported one. So `<.button>` works after `import Hob.UI`, and `<.dialog>` after
`import Hob.UI.Overlay`. When there is no such function, the compile error says which module has
one. If the module defines a function that it also imports, Elixir refuses the call; leave it out
of the import (`import Hob.UI, except: [button: 1]`).

A component gets its attributes as they are written, and hands them on where it wants to. A class can be
added to its own, and an attribute that nobody has to give is read with `assigns[:class]`:

```elixir
def card(assigns) do
  ~HOB"""
  <div class={["rounded-md p-4", assigns[:class]]}>{@children}</div>
  """
end
```

A control that shows its label takes it from between the tags as well:
`<UI.button id="add">Add {@count} rows</UI.button>` is `label={"Add #{@count} rows"}`, for screen
readers too. That goes for the button, checkbox, switch, sidebar item, table column and separator.
Give one of the two; both raise. The other controls show nothing that stands between their tags,
and raise if something does.

An event has the name `on_click={tag}` and comes to `handle_info/2` as
`{:click, tag, info}`; [Events of a window](events.html) has them all.

As in LiveView, a click reaches only the innermost element with `on_click` under the pointer: a button inside a clickable row clicks the button, not
the row as well. `Hob.Inspector.at/3` reports that element as the point's `click`
handler.

A click brings the keys that were held, so a selection can go by Shift-click and Command/Control-click
without tracking the keyboard:

```elixir
def handle_info({:click, {:page, id}, %{modifiers: []}}, socket),
  do: {:noreply, select_only(socket, id)}

def handle_info({:click, {:page, id}, %{modifiers: modifiers}}, socket),
  do: {:noreply, extend_or_toggle(socket, id, modifiers)}
```

Modifiers are listed in the order `:primary`, `:ctrl`, `:alt`, `:shift`.
`:primary` is Command on macOS and Control elsewhere; `:ctrl` is reported only
on macOS. A click without any, the keyboard and a screen reader bring `%{modifiers: []}`.
`Hob.Test.click(window, {:page, 5}, modifiers: [:shift])` does the same in tests.

Every native component requires a stable, non-empty `id`. The names in a template are
checked when it is compiled, and the values when it is drawn, before a snapshot reaches any
display, including `Hob.Test.Display`. A control called as a function, as in
`UI.table_row(%{id: row.id})`, is checked when it is drawn.
Invalid values raise an `ArgumentError` that names the component, attribute,
expected type or enum, and received value—for example,
`ui_button :disabled must be a boolean; got: "yes"`.

Each builder's ExDoc entry includes a schema-derived option table showing types,
required attributes and events, enum values, and defaults. The corresponding
named option type—for example `t:Hob.UI.slider_options/0` or
`t:Hob.UI.Overlay.dialog_options/0`—provides the same contract to editors,
Dialyzer, and library consumers. Both projections come from the shared internal
component schema, so native decoding, validation, types, and documentation
cannot drift into separate option registries.

## In a `Hob.View`

Templates are the same there. Only events differ: `phx-click="save"` in place of `on_click={:save}`, and the
text comes to `handle_event("save", event, assigns)`. The names are those Phoenix users know, but there is no
Phoenix process or browser behind them.

- There is no `phx-value-*`. The value goes into the name: `phx-click={"open:#{@id}"}`.
- `event.value` of a click is `%{modifiers: modifiers}` if keys were held, and isn't there otherwise. So a
  clause for a click with keys comes before the one for any click.
- A control that needs an `id` has none from hob. Write it.
- A test names the event: `Hob.Test.click(runtime, "open:5", modifiers: [:shift])`.

The other guides about controls have a table of the names at their end.

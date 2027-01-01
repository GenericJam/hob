# Forms and controls

Controlled components emit requested changes while Elixir remains authoritative
over persisted values. Native displays retain transient focus, selection,
pointer, and drag state across ordinary rerenders.

## A window with a form

```elixir
defmodule MyApp.ProfileWindow do
  use Hob.Window, title: "Profile", size: {420, 360}

  import Hob.UI

  @frameworks [{"Ash", "ash"}, {"Nerves", "nerves"}, {"Phoenix", "phoenix"}]

  @impl true
  def mount(_args, socket) do
    {:ok, assign(socket, name: "", language: nil, framework: nil, search: "", error: nil, saved: false)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-4 p-4">
      <.field label="Name" required error={@error}>
        <.input id="name" label="Name" value={@name} on_change={:name} on_submit={:save} />
      </.field>
      <.select
        id="language"
        label="Language"
        placeholder="Language"
        value={@language}
        options={[{"Rust", "rust"}, {"Elixir", "elixir"}]}
        on_change={:language}
      />
      <.combobox
        id="framework"
        label="Framework"
        placeholder="Framework"
        value={@framework}
        options={frameworks(@search)}
        on_change={:framework}
        on_search={:frameworks}
      />
      <div class="flex items-center gap-2">
        <.button id="save" variant="primary" on_click={:save}>Save</.button>
        <text :if={@saved}>Saved</text>
      </div>
    </div>
    """
  end

  @impl true
  def handle_info({:change, field, value}, socket) when field in [:name, :language, :framework] do
    {:noreply, assign(socket, [{field, value}, error: nil, saved: false])}
  end

  def handle_info({:search, :frameworks, text}, socket), do: {:noreply, assign(socket, search: text)}
  def handle_info({:submit, :save, _name}, socket), do: {:noreply, save(socket)}
  def handle_info({:click, :save, _info}, socket), do: {:noreply, save(socket)}

  defp save(socket) do
    if String.trim(socket.assigns.name) == "",
      do: assign(socket, error: "Enter a name", saved: false),
      else: assign(socket, error: nil, saved: true)
  end

  defp frameworks(search) do
    Enum.filter(@frameworks, fn {label, _value} ->
      String.contains?(String.downcase(label), String.downcase(search))
    end)
  end
end
```

A control shows what the assigns say. An edit is only a wish: the window answers it by assigning the value,
or refuses it by changing nothing.

To open it: `Hob.Windows.open(windows, :profile, MyApp.ProfileWindow)`, as in
[Your first application](first-application.html#a-window).

## Inputs and choices

```elixir
<UI.input
  id="name"
  label="Name"
  value={@name}
  placeholder="Name"
  cleanable={true}
  on_change={:name_changed}
/>

<UI.select
  id="language"
  label="Language"
  value={@language}
  options={[{"Rust", "rust"}, {"Elixir", "elixir"}]}
  on_change={:language_changed}
/>

<UI.combobox
  id="framework"
  label="Framework"
  value={@framework}
  options={@framework_options}
  search_placeholder="Search frameworks"
  on_change={:framework_changed}
  on_search={:framework_searched}
/>
```

Buttons, checkboxes, inputs, selects, and comboboxes require non-empty semantic
labels. Native text-input metadata exposes the controlled value and placeholder;
masked inputs expose a password-input role without leaking their value. Select
metadata exposes the visible label of the controlled option, while searchable
comboboxes retain the upstream expanded-state semantics inside a labeled group.
Input, select, and combobox labels are semantic rather than visible captions.
Use `UI.field/1` when the interface also needs a visual label and controlled help
or error feedback:

```elixir
<UI.field
  label="Display name"
  required={true}
  help="Used in workspace activity."
  error={@errors[:name]}
  class="flex flex-col gap-2"
>
  <UI.input
    id="display-name"
    label="Display name"
    value={@name}
    focus_request={@name_focus_request}
    on_change={:name_changed}
    on_submit={:save}
  />
</UI.field>
```

A field accepts exactly one control. Error feedback replaces help text and stays
owned by the window. Enter emits optional `on_submit` with the input's current
value. Increment `focus_request` to focus the input after a failed submission;
using a monotonically increasing request avoids repeatedly stealing focus during
ordinary rerenders.

A long value that must stay visible and editable uses a multi-line input: it
wraps, grows from `min_lines` to `max_lines` and then scrolls inside. Enter still
emits `on_submit` (Shift+Enter inserts a newline); `submit_policy="newline"`
makes Enter insert one instead. A name or title that may wrap but must stay one line
takes `newlines={false}`: Shift+Enter submits too, and pasted line breaks become
spaces. It reads as a multi-line text field.

```elixir
<UI.input
  id="document-name"
  label="Name"
  value={@name}
  multiline={true}
  max_lines={3}
  on_change={:name_changed}
  on_submit={:save}
/>
```

A `<div>`, `<button>`, `<span>`, `<scroll>`, `<list>` or `<item>` takes a `title`: the full text of a truncated label, shown
in the window as a tooltip after the pointer rests on it (or it has keyboard focus)
for half a second, hidden on leave, press or Escape. Truncated text runs read in full
to the inspector, which marks them `truncated`.

Select, combobox, tabs, and radio-group options accept strings,
`{label, value}` tuples, or `%{label: label, value: value}` maps. Radio maps may
also set `disabled: true`. Option values must be unique.

Editable controlled components require `on_change`. This includes
checkboxes, inputs, selects, comboboxes, switches, radio groups, accordions,
tabs, and sliders. Requiring an owner for native edits prevents a control from
appearing editable while silently snapping back to an unchanged Elixir value.
`on_search` on comboboxes and `on_release` on sliders remain optional secondary
events.

Inputs preserve native focus, cursor, selection, clipboard, and IME state while
controlled snapshots are reconciled. A controlled value is the one the window renders
after handling the edit: render the previous value to refuse an edit, or a rewritten
one to normalise it; the field shows it, replacing only what changed so the caret and
undo history stay. A render the window made before it saw an edit leaves the edit alone.
Combobox search and option replacement can be asynchronous.

A `w-*`, `min-w-*` or `max-w-*` class on an input, select or combobox sizes the whole
control, so it takes that width in a row or column and the inspector reports the
visible box as its bounds and click point.

## Boolean and grouped controls

```elixir
<UI.switch
  id="notifications"
  label="Notifications"
  checked={@notifications}
  loading={@loading}
  on_change={:notifications_changed}
/>

<UI.radio_group
  id="plan"
  label="Plan"
  value={@plan}
  options={[
    {"Free", "free"},
    %{label: "Pro", value: "pro", disabled: true},
    {"Team", "team"}
  ]}
  orientation="horizontal"
  on_change={:plan_changed}
/>
```

A button, checkbox, switch or sidebar item is named for screen readers by the label it
shows. Give it an `accessibility_label` when that isn't enough on its own, such as a
"Delete" on every row, and keep the shown words in it, because people who control the
computer by voice say what they see:

```elixir
<UI.button id={"delete-#{invoice.id}"} label="Delete" accessibility_label={"Delete invoice #{invoice.number}"} on_click={{:delete, invoice.id}} />
```

An input, select, slider, list, tree or table doesn't show its `label`: it is only the name.

Switch and radio-group labels are semantic contracts, not decorative captions:
they provide stable native accessibility names. Switches support Enter and
Space. Radio groups use roving tab stops and Left/Up/Right/Down navigation,
wrapping around disabled options.

## Tabs, accordions, sliders, and splits

Tabs expose a native tab-list with labeled tab roles and controlled selected
state. The selected tab is the single Tab stop; Left/Up and Right/Down move and
select with wrapping, Home/End select endpoints, and Enter/Space activate the
focused tab. Pointer selection focuses the chosen tab. Disabled tab bars expose
disabled semantics and install no pointer, keyboard, Tab, or accessible Click
action. Every activation path emits the same controlled `on_change` value.

```elixir
<UI.tabs
  id="section"
  value={@section}
  options={[{"General", "general"}, {"Advanced", "advanced"}]}
  variant="underline"
  on_change={:section_changed}
/>

<UI.accordion
  id="details"
  expanded={@expanded}
  multiple={true}
  on_change={:details_changed}
>
  <UI.accordion_item id="account" title="Account">
    <text>Account details</text>
  </UI.accordion_item>
</UI.accordion>

<UI.slider
  id="volume"
  label="Volume"
  value={@volume}
  min={0}
  max={100}
  step={5}
  on_change={:volume_changed}
  on_release={:volume_released}
/>
<UI.split
  id="workspace-split"
  orientation="horizontal"
  sizes={@split_sizes}
  min_sizes={[180, 320]}
  resize_request={@split_resize_request}
  on_change={:workspace_resized}
>
  <div>Navigation</div>
  <div>Content</div>
</UI.split>
```

Tab changes carry one string value. Accordion changes carry an ordered list of
expanded item IDs. A slider label names the accessibility group around the
native slider, which exposes its controlled value, range, step, and orientation.
Slider changes are continuous and `on_release` fires once
pointer interaction ends. Linear and logarithmic slider scales are supported.

A split has exactly two children and a horizontal or vertical native resize
axis. `sizes`, `min_sizes`, and `max_sizes` are bounded two-element pixel lists.
The display owns pointer drag mechanics and emits the resulting two sizes
through `on_change`; applications persist those values in assigns. Controlled
sizes are not reapplied during ordinary rerenders, which avoids resetting an
active drag. Increment the monotonic `resize_request` token to programmatically
apply `sizes`. This primitive carries no sidebar, editor, dock, or persistence
policy.

## Progress

`progress/1` renders a native accessible progress indicator. Values are
controlled and must remain between zero and `max`; set `indeterminate={true}`
when the amount of completed work is unknown.

```elixir
<UI.progress id="import" label="Importing image" value={@progress} max={100} />
```

## Button variants and sizes

Button variants are `default`, `primary`, `secondary`, `danger`, `warning`,
`success`, `info`, `ghost`, `link`, and `text`. Component sizes are `xs`, `sm`,
`md`, and `lg` where supported.

## Focus

The semantic `<button>` primitive is a styled native button region with built-in
button accessibility role, Tab focus, Enter/Space activation, and unified
pointer/AccessKit activation. It has padding of its own, 10 points at the sides and 6 above and below, and
round corners: `class="p-0 rounded-none"` takes both away, as around a picture. Use `<UI.button>` when GPUI Component variants,
sizing, loading, selection, or clipboard capabilities are needed.

Focusable primitives use a monotonic request token instead of an
application-controlled focus boolean:

```elixir
<button
  id="search-trigger"
  focus_request={@trigger_focus_request}
  on_focus={:trigger_focused}
  on_blur={:trigger_blurred}
>
  ...
</button>
```

Increment `focus_request` to request native focus once. Rerendering with the
same token does not steal focus again. Native pointer and keyboard focus remain
native state and emit `on_focus`/`on_blur` only when focus actually changes.
The tag says which element it was:

```elixir
def handle_info({:focus, :trigger_focused, _info}, socket), do: {:noreply, assign(socket, hint: true)}
def handle_info({:blur, :trigger_blurred, _info}, socket), do: {:noreply, assign(socket, hint: false)}
```

The first generic contract supports `<button>`, low-level `<text_input>`,
`<UI.input>`, and `<text_surface>`. Focus behavior requires a non-empty stable
`id`; arbitrary focusable containers and controlled `focused={true}` state are
intentionally unsupported.

Use `<text_input>` only for an unlabelled low-level single-line primitive.
Ordinary forms should prefer `<UI.input>`; revisioned editor and composer
surfaces should use `<text_surface>`. To refuse an edit render the same `value` again
([Windows and their processes](processes.html)). Give it an `id` so it keeps
its focus and caret when elements above it come and go. It draws its placeholder in its
text colour, faded, and aligns its text with `text-center` / `text-right`.

## In a `Hob.View`

The elements are the same. An event has another name, and the text in it comes to
`handle_event(name, event, assigns)`:

| In a window | In a view | `event.value` |
| --- | --- | --- |
| `on_change={:name}` | `phx-change="name"` | The value, as in a window |
| `on_submit={:save}` | `phx-submit="save"` | The text |
| `on_search={:frameworks}` | `phx-search="frameworks"` | The text |
| `on_release={:volume}` | `phx-release="volume"` | The number |
| `on_click={:save}` | `phx-click="save"` | None, or `%{modifiers: modifiers}` with keys held |
| `on_focus={:field}`, `on_blur={:field}` | `phx-focus="field"`, `phx-blur="field"` | `%{id: id}`, the element's |

A view may leave the `value` of a `<text_input>` alone and keep the text elsewhere: what the user typed stays
until the view renders another `value`. In a `<UI.input>` the same value again refuses the edit. Use that one
for a field the view clears: a `<text_input>` that rendered `""` last may keep its text when the view renders
`""` again.

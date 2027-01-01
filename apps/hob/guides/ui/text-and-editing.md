# Text and editing

Text primitives preserve renderer-independent content and coordinates while the
native display owns transient selection, shaping, and interaction mechanics. For
revisioned editable surfaces, see
[Editable text surfaces](editable-text.html). Implementation details remain in
[Editable text internals](editable-text-internals.html).

## Rich selectable text

`rich_text/1` renders consumer-produced text and shaping runs without moving
Markdown, HTML, syntax, or product policy into the native display. Elixir owns
parsing and supplies plain UTF-8 text plus sorted, non-overlapping
`Hob.Text.RichRun` values:

```elixir
defmodule MyApp.MessageWindow do
  use Hob.Window, title: "Message", size: {420, 200}

  import Hob.UI

  alias Hob.Text.{Position, Range, RichRun}

  @impl true
  def mount(_args, _session, socket) do
    runs = [
      RichRun.new(Range.new(Position.new(0, 0), Position.new(0, 7)), font_weight: :bold),
      RichRun.new(Range.new(Position.new(1, 0), Position.new(1, 11)),
        color: 0x2563EB,
        underline: 0x2563EB,
        link: "message://details"
      )
    ]

    {:ok, assign(socket, text: "Welcome to hob.\nThe details", runs: runs, followed: nil)}
  end

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-4 p-4">
      <.rich_text
        id="message"
        label="Message"
        text={@text}
        runs={@runs}
        on_link={:open}
        class="leading-6"
      />
      <text :if={@followed}>Followed: {@followed}</text>
    </div>
    """
  end

  @impl true
  def handle_info({:link, :open, link}, socket), do: {:noreply, assign(socket, followed: link)}
end
```

To open it: `Hob.Windows.open(windows, :message, MyApp.MessageWindow)`, as in
[Your first application](first-application.html#a-window).

Run positions use zero-based `{line, utf16_offset}` coordinates and are
converted to native UTF-8 shaping ranges without splitting surrogate pairs.
Runs can set foreground/background color, font weight/style, solid or wavy
underline, strikethrough, and an opaque bounded link value. Unstyled gaps
inherit ordinary component text styles.

Selection is transient native state. Pointer dragging paints selection, the
platform select-all and copy shortcuts operate on it, Escape clears it, and a
pointer press outside the component discards it. Retained content keeps an
unchanged selected byte range across ordinary rerenders and streaming appends;
changing the selected bytes or removing the stateful component discards the
selection.

A link requires `on_link` and emits its opaque value, here `{:link, :open, "message://details"}`; the framework does not open URLs or interpret schemes. `open_url(socket, link)` does, for `https`, `http` and `mailto`. Linked rich text
is one native Tab stop. Left/Up and Right/Down navigate links in document order,
and Enter or Space uses the same typed event path as pointer activation.
AccessKit currently exposes the continuous value as `Role::Document` with a
synthetic `Role::TextRun`, character lengths, and directional selection facts.
Per-link AccessKit actions remain unsupported because pinned GPUI does not
provide public action listeners for synthetic child node IDs; the framework
does not advertise synthetic clickable links it cannot activate truthfully.

Rich text is bounded to
1 MiB and 2,048 runs and is serialized normally for local, test, and remote
displays.

## In a `Hob.View`

`phx-link="open"` takes the place of `on_link={:open}`. The link comes to `handle_event("open", event, assigns)`
in `event.value`.

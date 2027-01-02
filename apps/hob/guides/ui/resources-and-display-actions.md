# Resources and display actions

File pickers, clipboards, and external paths belong to the machine running the
`Hob.Display`. This matters for remote applications: a user's display machine
may not share a filesystem or clipboard with the BEAM host.

Hob transfers bounded facts rather than product policy. The framework does not
infer MIME types, open dropped paths, upload attachments, traverse directories,
or decide whether application code should trust a selected resource.

## A window that takes a file

```elixir
defmodule MyApp.ImportWindow do
  use Hob.Window, title: "Import", size: {420, 200}

  import Hob.UI

  @impl true
  def mount(_args, socket), do: {:ok, assign(socket, file: nil, error: nil)}

  @impl true
  def render(assigns) do
    ~HOB"""
    <div class="flex flex-col gap-4 p-4">
      <div class="flex gap-2">
        <.button id="choose" file_prompt="Choose a file" on_file={:picked}>Choose a file</.button>
      </div>
      <text :if={@file}>{@file.name}: {byte_size(@file.data)} bytes</text>
      <text :if={@error} class="text-destructive">{@error}</text>
    </div>
    """
  end

  @impl true
  def handle_info({:file, :picked, {:ok, file}}, socket) do
    {:noreply, assign(socket, file: %{file | name: String.replace_invalid(file.name)}, error: nil)}
  end

  def handle_info({:file, :picked, :cancelled}, socket), do: {:noreply, socket}

  def handle_info({:file, :picked, {:error, reason}}, socket) do
    {:noreply, assign(socket, error: reason)}
  end
end
```

The window gets the file's name and its bytes, never a path. On Linux a name can hold any bytes, and what
isn't UTF-8 is replaced here before it is shown.

To open it: `Hob.Windows.open(windows, :import, MyApp.ImportWindow)`, as in
[Your first application](first-application.html#a-window).

## Display-machine ownership

Treat every external path as meaningful only on the display machine. Application
code remains responsible for:

- file type and size validation;
- reading files and handling permissions;
- upload and attachment lifecycle;
- MIME and application-format interpretation;
- project-relative path conversion;
- command execution and security policy.

When an application needs portable bytes rather than a display-local path, use
the bounded file-picker action described below. It reads on the display machine
and emits bytes through the normal event path.

## Read a selected file

`on_file` on `button/1` opens the platform picker on the display machine,
reads one selected file, and emits bytes rather than a path:

```elixir
<UI.button
  id="source-image"
  label="Choose image"
  file_prompt="Choose an image"
  file_max_bytes={25 * 1_024 * 1_024}
  on_file={:image_selected}
/>
```

`file_max_bytes` defaults to 10 MiB and is bounded to `1..25 MiB`. One of these comes:

```elixir
def handle_info({:file, :image_selected, {:ok, %{name: name, data: data}}}, socket),
  do: {:noreply, import_image(socket, name, data)}

def handle_info({:file, :image_selected, :cancelled}, socket), do: {:noreply, socket}

def handle_info({:file, :image_selected, {:error, reason}}, socket),
  do: {:noreply, assign(socket, error: reason)}
```

`name` is the file's name on the display machine, without its folder. Validate the bytes and the format
before using them.

If the button also declares clipboard and ordinary click events, clipboard
operations run first, then the file read, then `on_click`.

## Read and write clipboard text

An explicit clipboard-read action retrieves bounded text from the display
machine:

```elixir
<UI.button
  id="paste"
  label="Paste"
  on_paste={:pasted}
/>
```

The window gets what was there:

```elixir
def handle_info({:paste, :pasted, %{text: text, paths: paths}}, socket),
  do: {:noreply, assign(socket, pasted_text: text, pasted_paths: paths)}

def handle_info({:paste, :pasted, %{refused: :too_large}}, socket),
  do: {:noreply, assign(socket, error: "That is too much to paste")}
```

Clipboard text is valid UTF-8. A non-text or empty clipboard produces `text: nil`; arbitrary MIME
bytes are not exposed. Files that were copied are in `paths` on macOS and Windows; macOS may give
their names as `text` too. On Linux they come only as a text, if the file manager offers one. A text of more
than 16 MiB isn't given: `refused` comes in its place, and the log says so.
When `on_click` is also present, the clipboard event is emitted first.

Write bounded text by pairing `clipboard_text` with
`on_copy`:

```elixir
<UI.button
  id="copy-css"
  label="Copy CSS"
  clipboard_text={@css}
  on_copy={:css_copied}
/>
```

The named event acknowledges that the platform write was requested. It does not
turn clipboard contents into application-owned state or promise that another
process has consumed them.

Native editable text keeps its immediate platform copy, paste, selection, and
IME behavior. Use explicit clipboard payload events only when application policy
needs to inspect text before accepting it.

## External path drops

`Hob.UI.drop_target/1` receives external-path drag sessions without reading the
files:

```elixir
<UI.drop_target
  id="attachments"
  on_drag_enter={:attachments_entered}
  on_drag_over={:attachments_moved}
  on_drag_leave={:attachments_left}
  on_drop={:attachments_dropped}
  class="p-6 border rounded-lg"
>
  <text>Drop files here</text>
</UI.drop_target>
```

The window hears where they are, and which they are when they come and when they are dropped:

```elixir
def handle_info({:drag_enter, :attachments_entered, _info}, socket),
  do: {:noreply, assign(socket, over: true)}

def handle_info({:drag_over, :attachments_moved, %{x: _x, y: _y}}, socket), do: {:noreply, socket}

def handle_info({:drag_leave, :attachments_left, _info}, socket),
  do: {:noreply, assign(socket, over: false)}

def handle_info({:drop, :attachments_dropped, %{paths: paths}}, socket),
  do: {:noreply, assign(socket, over: false, pending: paths)}

def handle_info({:drop, :attachments_dropped, %{refused: :too_large}}, socket),
  do: {:noreply, assign(socket, over: false, error: "Those are too many files")}
```

`:drag_enter` and `:drop` have the `paths`. `:drag_over` has the latest place without them, and of several
that waited only the newest comes. `x` and `y` are template points.

The bounds are:

| Value | Bound |
| --- | ---: |
| Text | 16 MiB |
| All unique paths together | 16 MiB, and 100,000 of them |
| Stable target ID | 128 bytes |

Duplicate paths are removed in first-seen order. A path is a binary and needn't be UTF-8: a text shows it
all the same, with `\uFFFD` for what isn't. On X11 it is byte for byte what the other program gave. macOS
brings a name that is no valid text changed, Windows leaves it out, and a drag over Wayland isn't
taken if the other program wrote one without escaping it. A drop of more than that brings no paths but
`refused: :too_large`, no `:drag_enter` came before it, and the log names the target.

## Dragging items within a window

`<div>`, `<list>` and `<item>` can act as drag sources and drop targets for
application items such as list rows, cards, or page thumbnails. The native
display owns the pointer session and a small preview that follows the pointer;
the application decides what a drop means.

```elixir
<div
  id={"page-#{page.id}"}
  drag_id={page.id}
  drag_label={page.title}
  drag_image={page.thumbnail}
  on_click={{:page, page.id}}
  on_drag_start={:page_drag_started}
  on_drag_end={:page_drag_ended}
  on_drag_over={{:page_drag_over, page.id}}
  on_drop={{:page_dropped, page.id}}
>
  ...
</div>
```

- `drag_id` makes the container draggable once the pointer moves a few pixels;
  a press without movement remains a click. The preview follows just below and
  right of the pointer: `drag_label` is its text (default: the drag ID), and
  `drag_image`, a `Hob.Picture`, is shown above it, scaled to fit about 96 × 124 points.
- `on_drag_start` and `on_drag_end` go on the source and bring `%{drag_id: drag_id}`. The end
  event follows every drag, whether or not a target accepted the drop, so applications can clear
  transient state.
- A drop target needs a stable `id`. `on_drag_over` is emitted when the
  hovered target or half changes, and `on_drop` when the pointer is
  released over the target, both with `%{drag_id: drag_id, side: side}`. The tag says which target it is.
  `side` is `:before` or `:after`: the left/right half by default, or the
  top/bottom half with `drop_axis="vertical"`.

Drags never leave their window. Test drop policy with
`Hob.Test.dispatch(window, {:drop, {:page_dropped, 5}, %{drag_id: "2", side: :before}})`.

## Pictures

A picture is a value, `Hob.Picture`. Make one in any process, keep it where you keep other values,
and show it in any window:

```elixir
def handle_info({:file, :image_selected, {:ok, file}}, socket),
  do: {:noreply, start_async(socket, :page, fn -> Hob.Picture.decode(file.data, fit: {1600, 2400}) end)}

def handle_async(:page, {:ok, {:ok, page}}, socket), do: {:noreply, assign(socket, page: page)}
def handle_async(:page, _failed, socket), do: {:noreply, assign(socket, error: "Not a picture")}
```

```elixir
<img raster={@page} label="Page 1" class="w-[400px] h-[600px]" />
```

`label` is its name for screen readers. `page.width` and `page.height` are its size in pixels. While the
assign is `nil` the `img` keeps its place and draws nothing.

- **To replace a picture, assign another one.** Other windows that show the old one go on with it.
- **To free it, drop it.** Take it out of the assigns, the map or the cache it is in. It goes once
  no process holds it and no window shows it.
- **Two windows share one** by a message, or by a cache process that both ask. It isn't copied.
- **Pictures that every window uses** can sit in `:persistent_term`, put there as the app starts. For icons in
  one colour there is [`<.icon>`](icons.html).
- **Pixels you compute** (a chart, a QR code) go through `Hob.Raster.new/4` and `Hob.Picture.new/1`.

Decode in a task, as above, because the calling process waits: 400 ms for a photo of 25 megapixels.
Use `:fit` for the largest size it is shown at, times two for sharp screens. A picture takes about 5
bytes a pixel, 130 MB for that photo, and one of more than 256 MiB is `{:error, :too_large}`.

An app that shows large files it knows, such as scans, says how much one may take. A page of A3 at 600
dpi needs 355 MiB, and up to three times that while it is made:

```elixir
Hob.Picture.decode(scan, max_bytes: 400 * 1024 * 1024)
```

Don't for files of others: a small one can claim to be huge.

`Hob.Native.GPUI.pictures/0` says how many there are and how many bytes they take.

A picture can't leave the VM. From another node, or read back from a file, it is drawn as a grey box
and the log says why. Send the file's bytes.

### Panning and zooming a page or image

`UI.pan_zoom` shows one content element (a scanned page, a photo) fitted to its
bounds and lets the user pan it with the wheel, the trackpad or by dragging, and zoom
it around the pointer with a pinch, with Ctrl or Cmd and the wheel, or with a
double-click, which goes from the fitted view to actual size and back. Give it the
content's own size; the view is the app's, so keep what `on_change` sends:

```elixir
<UI.pan_zoom id="page" label="Scanned page" class="w-full h-full"
  content_width={@page.width} content_height={@page.height} fit="contain" fit_padding={16}
  pan_x={@pan_x} pan_y={@pan_y} scale={@scale}
  on_change={:page_view}>
  <img raster={@page} label="Page 1" class="w-full h-full" />
</UI.pan_zoom>
```

```elixir
def handle_info({:change, :page_view, [pan_x, pan_y, scale, zoom]}, socket),
  do: {:noreply, assign(socket, pan_x: pan_x, pan_y: pan_y, scale: scale, zoom: zoom)}
```

`scale` is relative to the fitted view (`1.0` is fitted, and `min_scale` /
`max_scale` bound it); `zoom` is the size on screen against the content's own (`1.0`
is actual size), for a "150%" label. `fit` chooses the fitted view: `"contain"` (the
whole content), `"scale_down"` (the same, never enlarged), `"width"` (a page read from
its top) or `"none"` (actual size). Setting `pan_x: 0, pan_y: 0, scale: 1` fits it
again, from a toolbar button or a saved view. The fitted view follows the viewport as
the window resizes. With `Hob.Inspector` an agent zooms it with `pinch`, pans it with
`scroll` and `drag`, and reads its view in the layout (the inspector guide's "Pan and
zoom").

## Live video and camera frames

Frames that change many times a second (a webcam, a video, a live preview) go
through a stream: no window renders for a frame, and it is decoded off the BEAM's
schedulers.

```elixir
{:ok, camera} = Hob.Stream.open("camera", format: :nv12, width: 1280, height: 720)

# For every frame the camera delivers, from any process:
{:ok, _seq} = Hob.Stream.push(camera, nv12_bytes)
{:ok, _seq} = Hob.Stream.push(camera, jpeg_bytes, format: :jpeg)
```

```elixir
<img raster={Hob.ResourceRef.new("camera", :raster)} label="Camera" class="w-[640px] h-[360px]" />
```

Formats are `:jpeg` (the default; the size comes from the file), `:rgba` and
`:bgra` (4 bytes a pixel), `:nv12` and `:yuy2` (BT.601 limited range, even sizes).
Raw formats need `:width` and `:height`, and take `:stride` for padded rows. Options
given when opening are each push's defaults.

Nothing queues. When frames come faster than the windows draw, the windows skip
to the latest frame and the others are dropped; frames show in the order they were
pushed. While no window shows the stream none is decoded. `Hob.Stream.stats/1` counts frames
pushed, presented, dropped and failed (a JPEG that doesn't decode), and
`Hob.Stream.await_presented/3` waits until a window has finished drawing a frame (its layout and
screenshots then show it), for tests and for pacing a producer to the display.

Open the stream in the process that has the camera, a `GenServer` for example, in its `init/1`. The
stream lives until `Hob.Stream.close/1` or until that process ends (or the one given as
`owner: pid`). It isn't a window's: any number of them show it, and it goes on when one closes or
crashes. When the camera's process crashes and starts again, it opens the stream again with the same
name, and every window goes on, with nothing to do in it. While nothing has the name a window draws a
grey box and says so once in the log; leave the `img` out while the camera is off.

Until its first frame a stream draws nothing. Sized images scale the frame to fit; inspector
screenshots show the latest frame drawn.

## Deterministic testing

Renderer-independent helpers exercise application policy without opening native
pickers or touching the host clipboard:

```elixir
file_select(window, :image_selected, "fixture.png", encoded_png)
file_cancel(window, :image_selected)
dispatch(window, {:paste, :pasted, %{text: "Milk", paths: []}})
dispatch(window, {:drop, :attachments_dropped, %{x: 20.0, y: 30.0, paths: ["/tmp/report.csv"]}})
```

Use renderer-independent tests for bounds, normalization, routing, and
application decisions. Use desktop E2E for real clipboard, picker, and external
drop behavior. Deterministic native tests may cover target layout and routing,
but they do not establish operating-system transfer facts.

See [Transfer payload internals](transfers.html) for the pinned native capability
analysis, renderer session mechanics, remote capability enforcement, and
intentionally deferred formats.

## In a `Hob.View`

The elements are the same. An event has another name, and the text in it comes to
`handle_event(name, event, assigns)`. What `event.value` holds differs more here than elsewhere:

| In a window | In a view | `event.value` |
| --- | --- | --- |
| `on_file={:image}` | `phx-file-read="image"` | `%{operation_id: id, status: :selected, name: name, size: size, data: data}`, or `status: :cancelled`, or `status: :error` with `reason` |
| `on_paste={:pasted}` | `phx-clipboard-read="pasted"` | `%Hob.Transfer.Payload{}`, with `text`, `external_paths` and `refused` |
| `on_copy={:copied}` | `phx-clipboard-write="copied"` | None |
| `on_drag_enter`, `on_drag_over`, `on_drag_leave`, `on_drop` of `UI.drop_target` | `phx-drag-enter`, `phx-drag-move`, `phx-drag-leave`, `phx-drop` | `%Hob.Transfer.Event{}`, with `position` and the `payload` |
| `on_drag_start`, `on_drag_end` | `phx-item-drag-start`, `phx-item-drag-end` | `[drag_id]` |
| `on_drag_over`, `on_drop` | `phx-item-drag-over`, `phx-item-drop` | `[drag_id, target_id, side]`, with `side` `"before"` or `"after"` |
| `on_change={:page_view}` of `UI.pan_zoom` | `phx-change="page_view"` | `[pan_x, pan_y, scale, zoom]` |

The helpers of `Hob.Test` take the runtime and the name:
`item_drag(runtime, :item_drop, "page_dropped", ["page-2", "page-5", "before"])`.

What follows needs a `Hob.Runtime`. In a `Hob.Window` a `Hob.ResourceRef` names a stream and nothing else.

### Remote displays

File reads, clipboard operations, and drops occur where the display runs. Remote
paths are never rewritten as BEAM-host paths. Bounded bytes and canonical event
values travel through the ordinary remote protocol.

Remote clipboard and external-path support use additive capabilities. A peer
that did not advertise the relevant capability cannot send the corresponding
event. Capabilities are renegotiated after reconnection before queued transfer
events resume.

Applications should not branch their window or element topology based on where
the display runs. Provide an ordinary controlled fallback when a display cannot
perform an optional platform action.

### Pictures the runtime keeps

A picture that stays the same while the window is drawn many times is installed in the runtime once:

```elixir
with {:ok, raster} <- Hob.Image.decode(encoded_bytes) do
  Hob.Runtime.put_resource(runtime, "preview", Hob.Raster.to_payload(raster))
end
```

The view renders a reference to it:

```elixir
<img raster={Hob.ResourceRef.new("preview", :raster)} label="Preview" />
```

Resource references avoid copying the complete pixel payload through each later
snapshot and work across local and remote displays. A reference with neither an
installed resource nor a streamed frame of its id draws nothing: the `img` keeps
the size its classes give it and shows what is behind it, so a view may render a
picture before the picture or its stream exists. When no stream of the id is open
either, a native display in the same runtime reports the image as a
`%{type: :missing_resource, id: id, window_id: window_id}` event, so a resource that
should be there but isn't shows in `Hob.Runtime.events(runtime)`; an open stream
without a frame yet reports nothing, and remote displays don't forward the event.

`drag_image` on an element with a `drag_id` is the id of such a picture: it is shown above the label while the
element is dragged, scaled to fit about 96 × 124 points.

### Live video and camera frames

A stream belongs to one runtime here, and is opened with
`Hob.Runtime.stream_resource(runtime, "camera", format: :nv12, width: 1280, height: 720)`. Frames are
pushed as above. It also ends with the runtime. An `img` without a stream or a frame shows the
installed resource of the same id, if any (a still or a "connecting" picture), else nothing. Displays
without streams, such as `Hob.Test.Display` and remote displays, return `{:error, :unsupported}`.

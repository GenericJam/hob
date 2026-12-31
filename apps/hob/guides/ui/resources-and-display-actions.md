# Resources and display actions

File pickers, clipboards, and external paths belong to the machine running the
`Hob.Display`. This matters for remote applications: a user's display machine
may not share a filesystem or clipboard with the BEAM host.

Hob transfers bounded facts rather than product policy. The framework does not
infer MIME types, open dropped paths, upload attachments, traverse directories,
or decide whether application code should trust a selected resource.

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

`phx-file-read` on `button/1` opens the platform picker on the display machine,
reads one selected file, and emits bytes rather than a path:

```elixir
<UI.button
  id="source-image"
  label="Choose image"
  file_prompt="Choose an image"
  file_max_bytes={25 * 1_024 * 1_024}
  phx-file-read="image-selected"
/>
```

`file_max_bytes` defaults to 10 MiB and is bounded to `1..25 MiB`. The event
value is one of:

```elixir
%{
  operation_id: 42,
  status: :selected,
  name: "photo.png",
  size: 12_345,
  data: encoded_bytes
}

%{operation_id: 42, status: :cancelled}
%{operation_id: 42, status: :error, reason: "permission denied"}
```

The stable operation ID distinguishes separate picker requests. `name` is the
selected display-side basename, not an application-authoritative identity.
Validate the bytes and format before using them.

If the button also declares clipboard and ordinary click events, clipboard
operations run first, then the file read, then `phx-click`.

## Read and write clipboard text

An explicit clipboard-read action retrieves bounded text from the display
machine:

```elixir
<UI.button
  id="paste"
  label="Paste"
  phx-clipboard-read="clipboard-read"
/>
```

The handler receives a canonical public payload:

```elixir
def handle_event(
      "clipboard-read",
      %{value: %Hob.Transfer.Payload{text: text}},
      assigns
    ) do
  {:noreply, %{assigns | pasted_text: text}}
end
```

Clipboard text is valid UTF-8. A non-text or empty clipboard produces `text: nil`; arbitrary MIME
bytes are not exposed. Files that were copied are in `external_paths` on macOS and Windows; macOS may give
their names as `text` too. On Linux they come only as a text, if the file manager offers one. A text of more than 16 MiB isn't given: `refused` is `:too_large`, and
the log says so.
When `phx-click` is also present, the clipboard event is emitted first.

Write bounded text by pairing `clipboard_text` with
`phx-clipboard-write`:

```elixir
<UI.button
  id="copy-css"
  label="Copy CSS"
  clipboard_text={@css}
  phx-clipboard-write="css-copied"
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
  phx-drag-enter="attachments-entered"
  phx-drag-move="attachments-moved"
  phx-drag-leave="attachments-left"
  phx-drop="attachments-dropped"
  class="p-6 border rounded-lg"
>
  <text>Drop files here</text>
</UI.drop_target>
```

Handlers receive a normalized `Hob.Transfer.Event`:

```elixir
def handle_event(
      "attachments-dropped",
      %{value: %Hob.Transfer.Event{} = transfer},
      assigns
    ) do
  paths = transfer.payload.external_paths
  {:noreply, %{assigns | pending_display_paths: paths}}
end
```

A transfer event contains:

```elixir
%Hob.Transfer.Event{
  session_id: 42,
  target_id: "attachments",
  position: {320.0, 180.0},
  coordinate_space: :template_points,
  payload: %Hob.Transfer.Payload{
    text: nil,
    external_paths: ["/display/tmp/document.pdf"]
  }
}
```

`:drag_enter` and `:drop` include the bounded payload. `:drag_move` carries the
latest position without repeating paths and may be display-side coalesced.
`:drag_leave` terminates the session. The renderer-owned monotonic session ID
prevents stale movement or leave events from being associated with a later
drag.

Payload bounds are:

| Value | Bound |
| --- | ---: |
| Text | 16 MiB |
| All unique paths together | 16 MiB, and 100,000 of them |
| Stable target ID | 128 bytes |

Duplicate paths are removed in first-seen order. A path is a binary and needn't be UTF-8: a text shows it
all the same, with `\uFFFD` for what isn't. On X11 it is byte for byte what the other program gave. macOS
brings a name that is no valid text changed, Windows leaves it out, and a drag over Wayland isn't
taken if the other program wrote one without escaping it. A drop of more than that brings no paths:
the payload's `refused` is `:too_large`, no `:drag_enter` came before it, and the log names the target.

## Dragging items within a window

`<div>`, `<list>` and `<item>` can act as drag sources and drop targets for
application items such as list rows, cards, or page thumbnails. The native
display owns the pointer session and a small preview that follows the pointer;
the application decides what a drop means.

```elixir
<div
  id={"page-#{page.id}"}
  drag_id={page.id}
  drag_label={drag_label(assigns, page)}
  drag_image={thumbnail_resource_id(page)}
  phx-click="page_clicked"
  phx-item-drag-start="page_drag_started"
  phx-item-drag-end="page_drag_ended"
  phx-item-drag-over="page_drag_over"
  phx-item-drop="page_dropped"
>
  ...
</div>
```

- `drag_id` makes the container draggable once the pointer moves a few pixels;
  a press without movement remains a click. The preview follows just below and
  right of the pointer: `drag_label` is its text (default: the drag ID) and
  `drag_image` shows an image (scaled to fit about 96 × 124 points) above it: a
  `Hob.Picture`, a `Hob.Raster`, or in a `Hob.View` the ID of a raster resource.
- `phx-item-drag-start` and `phx-item-drag-end` are emitted on the source with
  `value: [drag_id]`. The end event follows every drag, whether or not a target
  accepted the drop, so applications can clear transient state.
- A drop target needs a stable `id`. `phx-item-drag-over` is emitted when the
  hovered target or half changes, and `phx-item-drop` when the pointer is
  released over the target, both with `value: [drag_id, target_id, side]`.
  `side` is `"before"` or `"after"`: the left/right half by default, or the
  top/bottom half with `drop_axis="vertical"`.

Drags never leave their window. Test drop policy with
`Hob.Test.item_drag(runtime, :item_drop, "page_dropped", ["page-2", "page-5", "before"])`.

## Remote behavior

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

## Pictures in a `Hob.Window`

A picture is a value, `Hob.Picture`. Make one in any process, keep it where you keep other values,
and show it in any window:

```elixir
def mount(%{path: path}, _session, socket) do
  socket = Socket.assign(socket, :page, nil)
  {:ok, Socket.start_async(socket, :page, fn -> load(path) end)}
end

def handle_async(:page, {:ok, {:ok, page}}, socket),
  do: {:noreply, Socket.assign(socket, :page, page)}

defp load(path) do
  with {:ok, bytes} <- File.read(path), do: Hob.Picture.decode(bytes, fit: {1600, 2400})
end
```

```elixir
<img raster={@page} label="Page 1" class="w-[400px] h-[600px]" />
```

`page.width` and `page.height` are its size in pixels. While the assign is `nil` the `img` keeps its
place and draws nothing.

- **To replace a picture, assign another one.** Other windows that show the old one go on with it.
- **To free it, drop it.** Take it out of the assigns, the map or the cache it is in. It goes once
  no process holds it and no window shows it.
- **Two windows share one** by a message, or by a cache process that both ask. It isn't copied.
- **Icons that every window uses** can sit in `:persistent_term`, put there as the app starts.
- **Pixels you compute** (a chart, a QR code) go through `Hob.Raster.new/4` and `Hob.Picture.new/1`.

Decode in a task, as above, because the calling process waits: 400 ms for a photo of 25 megapixels.
Use `:fit` for the largest size it is shown at, times two for sharp screens. A picture takes about 5
bytes a pixel, 130 MB for that photo.

`Hob.Native.GPUI.pictures/0` says how many there are and how many bytes they take.

A picture can't leave the VM. From another node, or read back from a file, it is drawn as a grey box
and the log says why. Send the file's bytes.

`put_resource/3` and names, below, are for `Hob.View`.

## Images and raster resources

`Hob.Image.decode/1` converts common encoded image bytes into a validated
`Hob.Raster`. Decoding runs on a dirty CPU scheduler; keep file access and
larger workflows in supervised tasks:

```elixir
with {:ok, raster} <- Hob.Image.decode(encoded_bytes) do
  Hob.Runtime.put_resource(runtime, "preview", Hob.Raster.to_payload(raster))
end
```

Render a one-off inline raster with:

```elixir
<img raster={raster} label="Preview" />
```

`label` provides the native accessibility name. For images retained across
multiple view updates, install the raster once and render a reference:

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

### Panning and zooming a page or image

`UI.pan_zoom` shows one content element (a scanned page, a photo) fitted to its
bounds and lets the user pan it with the wheel, the trackpad or by dragging, and zoom
it around the pointer with a pinch, with Ctrl or Cmd and the wheel, or with a
double-click, which goes from the fitted view to actual size and back. Give it the
content's own size; the view is the app's, so keep what `phx-change` sends:

```elixir
<UI.pan_zoom id="page" label="Scanned page" class="w-full h-full"
  content_width={raster.width} content_height={raster.height} fit="contain" fit_padding={16}
  pan_x={@pan_x} pan_y={@pan_y} scale={@scale}
  phx-change="page_view">
  <img raster={Hob.ResourceRef.new("page", :raster)} label="Page 1" class="w-full h-full" />
</UI.pan_zoom>
```

```elixir
def handle_event("page_view", %{value: [pan_x, pan_y, scale, zoom]}, assigns),
  do: {:noreply, %{assigns | pan_x: pan_x, pan_y: pan_y, scale: scale, zoom: zoom}}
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
pushed. `Hob.Stream.stats/1` counts frames pushed, presented, dropped and failed
(a JPEG that doesn't decode), and `Hob.Stream.await_presented/3` waits until a
window has finished drawing a frame (its layout and screenshots then show it), for
tests and for pacing a producer to the display.

Open the stream in the process that has the camera, a `GenServer` for example, in its `init/1`. The
stream lives until `Hob.Stream.close/1` or until that process ends (or the one given as
`owner: pid`). It isn't a window's: any number of them show it, and it goes on when one closes or
crashes. When the camera's process crashes and starts again, it opens the stream again with the same
name, and every window goes on, with nothing to do in it. While nothing has the name a window draws a
grey box and says so once in the log; leave the `img` out while the camera is off.

Until its first frame a stream draws nothing. Sized images scale the frame to fit; inspector
screenshots show the latest frame drawn.

Under `Hob.Runtime`, open it with `Hob.Runtime.stream_resource(runtime, "camera", opts)`. Then it
also ends with the runtime, and an `img` without a stream or a frame shows the installed resource
of the same id, if any (a still or a "connecting" picture), else nothing. Displays without streams,
such as `Hob.Test.Display` and remote displays, return `{:error, :unsupported}`.

## Deterministic testing

Renderer-independent helpers exercise application policy without opening native
pickers or touching the host clipboard:

```elixir
file_select(runtime, "image-selected", "fixture.png", encoded_png)
file_cancel(runtime, "image-selected")
```

Construct typed transfer values directly when testing drop policy:

```elixir
payload = Hob.Transfer.Payload.new(external_paths: ["/display/tmp/report.csv"])

transfer = %Hob.Transfer.Event{
  session_id: 17,
  target_id: "attachments",
  position: {20.0, 30.0},
  coordinate_space: :template_points,
  payload: payload
}
```

Use renderer-independent tests for bounds, normalization, routing, and
application decisions. Use desktop E2E for real clipboard, picker, and external
drop behavior. Deterministic native tests may cover target layout and routing,
but they do not establish operating-system transfer facts.

See [Transfer payload internals](transfers.html) for the pinned native capability
analysis, renderer session mechanics, remote capability enforcement, and
intentionally deferred formats.
